import XCTest
@testable import ProcWatchCore

private func makeSnapshot(pid: Int = 1, cpu: Double = 95) -> ProcessSnapshot {
    ProcessSnapshot(pid: pid, ppid: 1, cpuPercent: cpu, rssKB: 1024,
                    command: "/bin/test", startedAt: "Mon Nov 30 11:25:13 2026")
}

/// Background scanning behaviour (U2/U3): collection off the main thread,
/// overlapping ticks skipped, slow scans measured in real elapsed time, and
/// a fresh measuring window on wake (reset) — including discarding a scan
/// that was in flight across the wake.
final class ScanSchedulerTests: XCTestCase {

    private func makeScheduler(window: TimeInterval = 3, fraction: Double = 0.9,
                               collect: @escaping @Sendable () throws -> [ProcessSnapshot]) -> (ScanScheduler, TestClock) {
        let clock = TestClock()
        let tracker = WindowTracker(config: WindowTracker.Config(
            cpuThreshold: 90, memoryThresholdKB: nil,
            windowSeconds: window, fraction: fraction, interval: 1), clock: clock)
        return (ScanScheduler(collect: collect, tracker: tracker), clock)
    }

    /// Makes a scan arbitrarily slow: collect blocks until the gate opens.
    private final class Gate: @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        func wait() { semaphore.wait() }
        func open() { semaphore.signal() }
    }

    private final class FailOnce: @unchecked Sendable {
        private let lock = NSLock()
        private var failed = false
        func shouldFail() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if failed { return false }
            failed = true
            return true
        }
    }

    private func waitUntilIdle(_ scheduler: ScanScheduler, timeout: TimeInterval = 5) async {
        let deadline = Date().addingTimeInterval(timeout)
        while await scheduler.isScanInFlight {
            if Date() > deadline {
                XCTFail("scan did not settle")
                return
            }
            try? await Task.sleep(nanoseconds: 5_000_000)
        }
    }

    // MARK: - Slow scans and skipped ticks (U2)

    func testSlowScanSkipsOverlappingTicksAndMeasuresRealTime() async {
        let gate = Gate()
        let offMain = expectation(description: "collect runs off the main thread")
        // collect runs once per scan (two scans here), so this expectation is
        // fulfilled more than once. Apple XCTest asserts on over-fulfill by
        // default; allow it — we only need "ran off main at least once".
        offMain.assertForOverFulfill = false
        let (scheduler, clock) = makeScheduler(window: 10) {
            if !Thread.isMainThread { offMain.fulfill() }
            gate.wait()
            return [makeSnapshot()]
        }

        let firstDone = expectation(description: "first scan delivered")
        await scheduler.tick(onResult: { outcome in
            // First scan credits one nominal interval: window not full yet.
            XCTAssertTrue(outcome.result.misbehaving.isEmpty)
            XCTAssertEqual(outcome.result.tracked.first?.cpuSamples, 1)
            firstDone.fulfill()
        }, onFailure: { _ in XCTFail("unexpected failure") })

        // Two ticks arrive while the slow scan is running: both skipped,
        // never queued behind it.
        await scheduler.tick(onResult: { _ in XCTFail("skipped tick delivered a result") },
                             onFailure: { _ in XCTFail("skipped tick failed") })
        await scheduler.tick(onResult: { _ in XCTFail("skipped tick delivered a result") },
                             onFailure: { _ in XCTFail("skipped tick failed") })
        let skipped = await scheduler.skippedTicks
        XCTAssertEqual(skipped, 2)

        // The scan takes 9 real seconds.
        clock.advance(9)
        gate.open()
        await fulfillment(of: [firstDone, offMain], timeout: 5)
        var completed = await scheduler.completedScans
        XCTAssertEqual(completed, 1)

        // The next tick is not skipped. This scan also runs slow (9 s between
        // observations), so two samples cover the 10 s window and flag —
        // sample counting would have needed ten scans.
        let secondDone = expectation(description: "second scan delivered")
        clock.advance(1)
        await scheduler.tick(onResult: { outcome in
            XCTAssertTrue(outcome.result.misbehaving.contains { $0.pid == 1 })
            XCTAssertEqual(outcome.result.tracked.first?.cpuSamples, 2)
            secondDone.fulfill()
        }, onFailure: { _ in XCTFail("unexpected failure") })
        clock.advance(8)
        gate.open()
        await fulfillment(of: [secondDone], timeout: 5)
        completed = await scheduler.completedScans
        XCTAssertEqual(completed, 2)
        let skippedAfter = await scheduler.skippedTicks
        XCTAssertEqual(skippedAfter, 2)
    }

    // MARK: - Wake from sleep (U3)

    func testWakeResetDiscardsInFlightScanAndStartsFreshWindow() async {
        let gate = Gate()
        let (scheduler, clock) = makeScheduler(window: 3) {
            gate.wait()
            return [makeSnapshot()]
        }

        // Two red scans before sleep: 2 of the 3 s window observed.
        for _ in 0..<2 {
            let done = expectation(description: "pre-sleep scan")
            clock.advance(1)
            await scheduler.tick(onResult: { _ in done.fulfill() },
                                 onFailure: { _ in XCTFail("unexpected failure") })
            gate.open()
            await fulfillment(of: [done], timeout: 5)
        }

        // A third scan is in flight when the machine wakes.
        await scheduler.tick(onResult: { _ in XCTFail("in-flight scan across wake must be discarded") },
                             onFailure: { _ in XCTFail("in-flight scan across wake must be discarded") })
        await scheduler.reset()
        gate.open()
        await waitUntilIdle(scheduler)
        let completed = await scheduler.completedScans
        XCTAssertEqual(completed, 2) // the discarded scan does not count

        // Fresh window: pre-sleep red time must not combine with post-wake
        // samples. One post-wake scan alone cannot flag.
        let firstPost = expectation(description: "first post-wake scan")
        clock.advance(1)
        await scheduler.tick(onResult: { outcome in
            XCTAssertTrue(outcome.result.misbehaving.isEmpty)
            XCTAssertEqual(outcome.result.tracked.first?.cpuSamples, 1)
            firstPost.fulfill()
        }, onFailure: { _ in XCTFail("unexpected failure") })
        gate.open()
        await fulfillment(of: [firstPost], timeout: 5)

        // Two more scans complete a full fresh window: flags again, honestly.
        for i in 0..<2 {
            let done = expectation(description: "post-wake scan \(i)")
            clock.advance(1)
            await scheduler.tick(onResult: { outcome in
                if i == 1 {
                    XCTAssertTrue(outcome.result.misbehaving.contains { $0.pid == 1 })
                } else {
                    XCTAssertTrue(outcome.result.misbehaving.isEmpty)
                }
                done.fulfill()
            }, onFailure: { _ in XCTFail("unexpected failure") })
            gate.open()
            await fulfillment(of: [done], timeout: 5)
        }
    }

    func testResetWithoutInFlightScanStartsFreshWindow() async {
        let (scheduler, clock) = makeScheduler(window: 3) { [makeSnapshot()] }

        // Three red scans: flagged.
        for i in 0..<3 {
            let done = expectation(description: "scan \(i)")
            clock.advance(1)
            await scheduler.tick(onResult: { outcome in
                if i == 2 { XCTAssertTrue(outcome.result.misbehaving.contains { $0.pid == 1 }) }
                done.fulfill()
            }, onFailure: { _ in XCTFail("unexpected failure") })
            await fulfillment(of: [done], timeout: 5)
        }

        // Wake with no scan in flight: the window starts over.
        await scheduler.reset()
        let done = expectation(description: "post-wake scan")
        clock.advance(1)
        await scheduler.tick(onResult: { outcome in
            XCTAssertTrue(outcome.result.misbehaving.isEmpty)
            XCTAssertEqual(outcome.result.tracked.first?.cpuSamples, 1)
            done.fulfill()
        }, onFailure: { _ in XCTFail("unexpected failure") })
        await fulfillment(of: [done], timeout: 5)
    }

    // MARK: - Failure path

    func testCollectFailureIsDeliveredAndNextTickScansAgain() async {
        let failOnce = FailOnce()
        let (scheduler, _) = makeScheduler {
            if failOnce.shouldFail() {
                throw MetricsCollector.CollectError.processFailed("ps failed")
            }
            return [makeSnapshot()]
        }

        let failed = expectation(description: "failure delivered")
        await scheduler.tick(onResult: { _ in XCTFail("expected a failure") },
                             onFailure: { _ in failed.fulfill() })
        await fulfillment(of: [failed], timeout: 5)

        // The failed scan cleared the in-flight slot: the next tick scans.
        let done = expectation(description: "recovery scan")
        await scheduler.tick(onResult: { _ in done.fulfill() },
                             onFailure: { _ in XCTFail("unexpected failure") })
        await fulfillment(of: [done], timeout: 5)
        let skipped = await scheduler.skippedTicks
        XCTAssertEqual(skipped, 0)
    }
}
