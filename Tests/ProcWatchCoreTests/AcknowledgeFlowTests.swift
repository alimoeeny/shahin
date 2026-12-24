import XCTest
@testable import ProcWatchCore

/// End-to-end acknowledge behaviour through the real detection pipeline:
/// WindowTracker (fraction-of-window rule) -> StickyRetention (suppression)
/// -> MenubarState (icon). Mirrors how AppModel wires the three together.
final class AcknowledgeFlowTests: XCTestCase {
    private let base = Date(timeIntervalSince1970: 1_783_000_000)

    private func at(_ seconds: TimeInterval) -> Date { base.addingTimeInterval(seconds) }

    private func snapshot(pid: Int, startedAt: String, cpu: Double,
                          command: String = "llama.cpp-server") -> ProcessSnapshot {
        ProcessSnapshot(pid: pid, ppid: 1, cpuPercent: cpu, rssKB: 1000,
                        command: command, startedAt: startedAt)
    }

    /// Small window so a full flag needs only 3 seconds of observation:
    /// 3s window, 1s interval. The tracker reads the same controllable clock
    /// the test advances, so elapsed time is exactly the tick spacing.
    private final class Flow {
        let clock = TestClock()
        lazy var tracker = WindowTracker(config: WindowTracker.Config(
            cpuThreshold: 90, memoryThresholdKB: nil,
            windowSeconds: 3, fraction: 0.9, interval: 1), clock: clock)
        var retention = StickyRetention()
        var iconActive = false
        var misbehaving: [TrackedProcess] = []

        func tick(_ snapshots: [ProcessSnapshot], now: Date) {
            clock.set(now)
            let result = tracker.update(snapshot: snapshots)
            misbehaving = result.misbehaving
            retention.apply(ScanOutcome(snapshot: snapshots, result: result, scannedAt: now))
            iconActive = MenubarState.isActive(misbehaving: result.misbehaving,
                                               whitelisted: [],
                                               acknowledged: retention.acknowledged)
        }

        func wake(now: Date) {
            clock.set(now)
            retention.resetMeasurements(now: now)
            tracker.reset()
            refreshIconFromEntries()
        }

        func acknowledge(_ identity: String) {
            retention.acknowledge(identity)
            refreshIconFromEntries()
        }

        func completeKill(_ identity: String) {
            retention.remove(identity)
            refreshIconFromEntries()
        }

        private func refreshIconFromEntries() {
            iconActive = retention.entries.contains { $0.isActive }
        }
    }

    func testAcknowledgeHidesUntilRecoveryThenReFlagShowsAsNew() {
        let flow = Flow()
        let hog = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)
        let identity = hog.identityKey

        // Full window of over-threshold samples: flagged, row visible, icon lit.
        flow.tick([hog], now: at(0))
        flow.tick([hog], now: at(1))
        flow.tick([hog], now: at(2))
        XCTAssertEqual(flow.retention.entries.map(\.identity), [identity])
        XCTAssertTrue(flow.iconActive)

        // Acknowledge while still misbehaving: row hidden, icon quiet.
        flow.acknowledge(identity)
        XCTAssertTrue(flow.retention.entries.isEmpty)
        XCTAssertFalse(flow.iconActive)

        // Keeps misbehaving: stays hidden and quiet on every later tick.
        flow.tick([hog], now: at(3))
        flow.tick([hog], now: at(4))
        XCTAssertTrue(flow.retention.entries.isEmpty)
        XCTAssertFalse(flow.iconActive)
        XCTAssertEqual(flow.retention.acknowledged, [identity])

        // Recovers (drops below threshold): acknowledgement forgotten.
        let calm = snapshot(pid: 4242, startedAt: "start-a", cpu: 10)
        flow.tick([calm], now: at(5))
        XCTAssertTrue(flow.retention.acknowledged.isEmpty)
        XCTAssertTrue(flow.retention.entries.isEmpty)
        XCTAssertFalse(flow.iconActive)
        flow.tick([calm], now: at(6))
        flow.tick([calm], now: at(7))

        // Misbehaves again later: shows up as new, icon lit again.
        flow.tick([hog], now: at(8))
        flow.tick([hog], now: at(9))
        XCTAssertFalse(flow.iconActive) // window not full yet
        flow.tick([hog], now: at(10))
        XCTAssertEqual(flow.retention.entries.count, 1)
        let entry = flow.retention.entries[0]
        XCTAssertEqual(entry.identity, identity)
        XCTAssertTrue(entry.isActive)
        XCTAssertEqual(entry.firstSeenAt, at(10))
        XCTAssertTrue(flow.iconActive)
    }

    func testWakeKeepsAcknowledgedHogHiddenThroughFullWindow() {
        let flow = Flow()
        let hog = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)
        for second in 0...2 { flow.tick([hog], now: at(TimeInterval(second))) }
        flow.acknowledge(hog.identityKey)

        flow.wake(now: at(100))
        XCTAssertEqual(flow.retention.acknowledged, [hog.identityKey])
        for second in 100...103 {
            flow.tick([hog], now: at(TimeInterval(second)))
            XCTAssertEqual(flow.retention.acknowledged, [hog.identityKey])
            XCTAssertTrue(flow.retention.entries.isEmpty)
            XCTAssertFalse(flow.iconActive)
        }
        XCTAssertEqual(flow.misbehaving.map(\.identity), [hog.identityKey])
    }

    func testWakeRequiresFullWindowToForgetAcknowledgedProcessThatRecovered() {
        let flow = Flow()
        let hog = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)
        let calm = snapshot(pid: 4242, startedAt: "start-a", cpu: 1)
        for second in 0...2 { flow.tick([hog], now: at(TimeInterval(second))) }
        flow.acknowledge(hog.identityKey)

        flow.wake(now: at(100))
        for second in 100...101 {
            flow.tick([calm], now: at(TimeInterval(second)))
            XCTAssertEqual(flow.retention.acknowledged, [hog.identityKey])
        }
        flow.tick([calm], now: at(102))
        XCTAssertTrue(flow.retention.acknowledged.isEmpty)
        for second in 103...105 { flow.tick([hog], now: at(TimeInterval(second))) }
        XCTAssertEqual(flow.retention.entries.map(\.identity), [hog.identityKey])
        XCTAssertTrue(flow.iconActive)
    }

    func testWakeForgetsExitedIdentityDuringWarmup() {
        let flow = Flow()
        let original = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)
        let replacement = snapshot(pid: 4242, startedAt: "start-b", cpu: 99)
        for second in 0...2 { flow.tick([original], now: at(TimeInterval(second))) }
        flow.acknowledge(original.identityKey)

        flow.wake(now: at(100))
        flow.tick([replacement], now: at(100))
        XCTAssertTrue(flow.retention.acknowledged.isEmpty)
        for second in 101...102 { flow.tick([replacement], now: at(TimeInterval(second))) }
        XCTAssertEqual(flow.retention.entries.map(\.identity), [replacement.identityKey])
        XCTAssertTrue(flow.iconActive)
    }

    func testSameCommandOtherProcessUnaffectedAndKillRemovesRow() {
        let flow = Flow()
        let alpha = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)
        let beta = snapshot(pid: 4243, startedAt: "start-b", cpu: 99)

        for second in 0...2 {
            flow.tick([alpha, beta], now: at(TimeInterval(second)))
        }
        XCTAssertEqual(flow.retention.entries.count, 2)
        XCTAssertTrue(flow.iconActive)

        // Acknowledge alpha: beta (same command) stays visible and keeps the icon lit.
        flow.acknowledge(alpha.identityKey)
        XCTAssertEqual(flow.retention.entries.map(\.identity), [beta.identityKey])
        XCTAssertTrue(flow.iconActive)

        flow.tick([alpha, beta], now: at(3))
        flow.tick([alpha, beta], now: at(4))
        XCTAssertEqual(flow.retention.entries.map(\.identity), [beta.identityKey])
        XCTAssertTrue(flow.iconActive)

        // Confirmed kill of beta: row goes away without another click.
        flow.completeKill(beta.identityKey)
        XCTAssertTrue(flow.retention.entries.isEmpty)
        XCTAssertFalse(flow.iconActive)

        // Beta exited; alpha still misbehaving but acknowledged: nothing returns.
        flow.tick([alpha], now: at(5))
        XCTAssertTrue(flow.retention.entries.isEmpty)
        XCTAssertFalse(flow.iconActive)
        XCTAssertEqual(flow.retention.acknowledged, [alpha.identityKey])
    }

    func testAcknowledgedProcessExitForgetsSuppressionForPidReuse() {
        let flow = Flow()
        let original = snapshot(pid: 4242, startedAt: "start-a", cpu: 99)

        for second in 0...2 {
            flow.tick([original], now: at(TimeInterval(second)))
        }
        flow.acknowledge(original.identityKey)
        XCTAssertTrue(flow.retention.entries.isEmpty)

        // Original exits; a new process reuses the pid with a new start time.
        let reused = snapshot(pid: 4242, startedAt: "start-b", cpu: 99)
        flow.tick([reused], now: at(3))
        XCTAssertTrue(flow.retention.acknowledged.isEmpty)

        flow.tick([reused], now: at(4))
        flow.tick([reused], now: at(5))

        // The new process is flagged and shown: acknowledgement did not leak.
        XCTAssertEqual(flow.retention.entries.map(\.identity), [reused.identityKey])
        XCTAssertTrue(flow.iconActive)
    }
}
