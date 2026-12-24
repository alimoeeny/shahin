import XCTest
@testable import ProcWatchCore

final class StickyRetentionTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_783_000_000)
    private let t1 = Date(timeIntervalSince1970: 1_783_000_100)
    private let t2 = Date(timeIntervalSince1970: 1_783_000_200)

    private func makeTracked(
        identity: String = "4242@Thu Nov 30 11:24:50 2026",
        pid: Int = 4242,
        command: String = "llama.cpp-server",
        startedAt: String = "Thu Nov 30 11:24:50 2026",
        rssKB: Int = 1000,
        cpu: Double = 95.0,
        isMisbehaving: Bool = true
    ) -> TrackedProcess {
        TrackedProcess(
            identity: identity, pid: pid, command: command,
            startedAt: startedAt, rssKB: rssKB, cpuPercent: cpu,
            cpuSamples: 180, cpuOver: 180, memorySamples: 180, memoryOver: 0,
            isMisbehaving: isMisbehaving
        )
    }

    func testFirstCrossingAddsEntryWithCurrentTimestamps() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)

        XCTAssertEqual(retention.entries.count, 1)
        let entry = retention.entries[0]
        XCTAssertEqual(entry.identity, proc.identity)
        XCTAssertEqual(entry.pid, 4242)
        XCTAssertEqual(entry.command, "llama.cpp-server")
        XCTAssertTrue(entry.isActive)
        XCTAssertEqual(entry.firstSeenAt, t0)
        XCTAssertEqual(entry.lastActiveAt, t0)
        XCTAssertEqual(entry.rssKB, 1000)
        XCTAssertEqual(entry.cpuPercent, 95.0)
    }

    func testDropBelowThresholdStaysResolvedWithLastActivationKept() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.apply([], now: t1)

        XCTAssertEqual(retention.entries.count, 1)
        let entry = retention.entries[0]
        XCTAssertEqual(entry.identity, proc.identity)
        XCTAssertFalse(entry.isActive)
        // firstSeenAt/lastActiveAt both stay at t0 (last activation time).
        XCTAssertEqual(entry.firstSeenAt, t0)
        XCTAssertEqual(entry.lastActiveAt, t0)
        XCTAssertEqual(entry.resolvedAt, t1)
    }

    func testExpiryUsesResolutionTimeAndDoesNotRequireAnotherScan() {
        let clock = TestClock(start: t0)
        var retention = StickyRetention()
        let a = makeTracked(identity: "a")
        let b = makeTracked(identity: "b")
        retention.apply([a, b], now: clock.now)
        clock.advance(10)
        retention.apply([b], now: clock.now)
        XCTAssertEqual(retention.entries.last?.resolutionAge(at: clock.now), "just now")
        clock.advance(12)
        XCTAssertEqual(retention.entries.last?.resolutionAge(at: clock.now), "12s ago")
        clock.advance(3587)
        retention.prune(now: clock.now)
        XCTAssertEqual(retention.entries.last?.resolutionAge(at: clock.now), "59m ago")
        clock.advance(1)
        retention.prune(now: clock.now)
        XCTAssertEqual(retention.entries.map(\.identity), [b.identity])
        XCTAssertNil(retention.entries.first?.resolutionAge(at: clock.now))
    }

    func testCapKeepsNewestTwentyResolvedAndAllActiveRows() {
        let clock = TestClock(start: t0)
        var retention = StickyRetention()
        let older = makeTracked(identity: "oldest-resolution")
        let newer = (1...20).map { makeTracked(identity: "newer-\($0)") }
        let active = (1...23).map { makeTracked(identity: "active-\($0)") }
        retention.apply(newer + [older] + active, now: clock.now)
        clock.advance(1)
        retention.apply(newer + active, now: clock.now)
        clock.advance(1)
        retention.apply(active, now: clock.now)
        XCTAssertEqual(retention.entries.map(\.identity), (active + newer).map(\.identity))
        XCTAssertEqual(retention.entries.filter { !$0.isActive }.count, 20)
    }

    func testNewAndReactivatedRowsDoNotMoveExistingActiveRows() {
        var retention = StickyRetention()
        let a = makeTracked(identity: "a")
        let b = makeTracked(identity: "b")
        let c = makeTracked(identity: "c")
        retention.apply([a, b], now: t0)
        retention.apply([c, b, a], now: t1)
        XCTAssertEqual(retention.entries.map(\.identity), ["a", "b", "c"])
        retention.apply([c, b], now: t2)
        XCTAssertEqual(retention.entries.map(\.identity), ["b", "c", "a"])
        retention.apply([a, c, b], now: t2.addingTimeInterval(1))
        XCTAssertEqual(retention.entries.map(\.identity), ["b", "c", "a"])
        XCTAssertNil(retention.entries.last?.resolvedAt)
        let resolvedAgain = t2.addingTimeInterval(2)
        retention.apply([b, c], now: resolvedAgain)
        XCTAssertEqual(retention.entries.last?.resolvedAt, resolvedAgain)
    }

    func testKillFailureStaysOnTheSameRowAcrossScansAndExpires() {
        let clock = TestClock(start: t0)
        var retention = StickyRetention()
        let a = makeTracked(identity: "a")
        let b = makeTracked(identity: "b")
        retention.apply([a, b], now: clock.now)
        retention.recordKillFailure(.notPermitted, for: a.identity, now: clock.now)
        clock.advance(1)
        retention.apply([b], now: clock.now)
        XCTAssertNil(retention.entries.first?.killFailure)
        XCTAssertEqual(retention.entries.last?.killFailure?.reason.message, "not permitted")
        clock.advance(6)
        retention.prune(now: clock.now)
        XCTAssertNotNil(retention.entries.last?.killFailure)
        clock.advance(1)
        retention.prune(now: clock.now)
        XCTAssertNil(retention.entries.last?.killFailure)
    }

    func testFieldsUpdateOnReapply() {
        var retention = StickyRetention()

        retention.apply([makeTracked(rssKB: 1000, cpu: 95.0)], now: t0)
        retention.apply([makeTracked(rssKB: 2000, cpu: 97.0)], now: t1)

        XCTAssertEqual(retention.entries.count, 1)
        let entry = retention.entries[0]
        XCTAssertEqual(entry.rssKB, 2000)
        XCTAssertEqual(entry.cpuPercent, 97.0)
        XCTAssertEqual(entry.firstSeenAt, t0)
        XCTAssertEqual(entry.lastActiveAt, t1)
        XCTAssertTrue(entry.isActive)
    }

    func testAcknowledgeRemovesEntry() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.acknowledge(proc.identity)

        XCTAssertTrue(retention.entries.isEmpty)
    }

    func testAcknowledgeIsNoOpForUnknownIdentity() {
        var retention = StickyRetention()
        retention.apply([makeTracked()], now: t0)

        retention.acknowledge("9999@some-start-time")

        XCTAssertEqual(retention.entries.count, 1)
    }

    func testClearRemovesAllEntries() {
        var retention = StickyRetention()
        retention.apply([makeTracked(identity: "a"), makeTracked(identity: "b")], now: t0)

        retention.clear()

        XCTAssertTrue(retention.entries.isEmpty)
    }

    func testAcknowledgeHidesLiveOffenderWhileItStaysMisbehaving() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.acknowledge(proc.identity)

        XCTAssertTrue(retention.entries.isEmpty)
        XCTAssertEqual(retention.acknowledged, [proc.identity])

        // Still over the limit on later ticks: the row must not come back.
        retention.apply([proc], now: t1)
        retention.apply([proc], now: t2)

        XCTAssertTrue(retention.entries.isEmpty)
        XCTAssertEqual(retention.acknowledged, [proc.identity])
    }

    func testRecoveryThenReFlagShowsAsNew() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.acknowledge(proc.identity)
        retention.apply([proc], now: t1)   // still bad: hidden
        retention.apply([], now: t2)       // recovered: acknowledgement forgotten

        XCTAssertTrue(retention.acknowledged.isEmpty)

        retention.apply([proc], now: t2)   // misbehaves again later

        XCTAssertEqual(retention.entries.count, 1)
        let entry = retention.entries[0]
        XCTAssertEqual(entry.firstSeenAt, t2)
        XCTAssertEqual(entry.lastActiveAt, t2)
        XCTAssertTrue(entry.isActive)
    }

    func testAcknowledgeResolvedRowDoesNotSuppressLaterReFlag() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.apply([], now: t1)       // resolved, still retained
        retention.acknowledge(proc.identity)
        XCTAssertTrue(retention.entries.isEmpty)

        retention.apply([proc], now: t2)   // re-flags: shows as new, not suppressed

        XCTAssertEqual(retention.entries.count, 1)
        XCTAssertTrue(retention.entries[0].isActive)
        XCTAssertEqual(retention.entries[0].firstSeenAt, t2)
        XCTAssertTrue(retention.acknowledged.isEmpty)
    }

    func testAcknowledgeDoesNotAffectOtherProcessWithSameCommand() {
        var retention = StickyRetention()
        let alpha = makeTracked(identity: "4242@start-a", pid: 4242, startedAt: "start-a")
        let beta = makeTracked(identity: "4243@start-b", pid: 4243, startedAt: "start-b")

        retention.apply([alpha, beta], now: t0)
        retention.acknowledge(alpha.identity)
        retention.apply([alpha, beta], now: t1)

        XCTAssertEqual(retention.entries.map(\.identity), [beta.identity])
        XCTAssertEqual(retention.acknowledged, [alpha.identity])
    }

    func testAcknowledgedForgottenOnExitAndPidReuseShowsAsNew() {
        var retention = StickyRetention()
        let original = makeTracked(identity: "4242@start-a", pid: 4242, startedAt: "start-a")

        retention.apply([original], now: t0)
        retention.acknowledge(original.identity)
        retention.apply([], now: t1)       // process exited

        XCTAssertTrue(retention.acknowledged.isEmpty)

        // Same pid, new start time: a different process, shown as new.
        let reused = makeTracked(identity: "4242@start-b", pid: 4242, startedAt: "start-b")
        retention.apply([reused], now: t2)

        XCTAssertEqual(retention.entries.count, 1)
        XCTAssertEqual(retention.entries[0].identity, reused.identity)
        XCTAssertTrue(retention.entries[0].isActive)
        XCTAssertEqual(retention.entries[0].firstSeenAt, t2)
    }

    func testAcknowledgementsAreNotKeptAcrossRestarts() {
        var retention = StickyRetention()
        let proc = makeTracked()
        retention.apply([proc], now: t0)
        retention.acknowledge(proc.identity)

        // A restart builds a fresh in-memory retention: nothing acknowledged.
        var restarted = StickyRetention()
        XCTAssertTrue(restarted.acknowledged.isEmpty)
        restarted.apply([proc], now: t1)

        XCTAssertEqual(restarted.entries.count, 1)
        XCTAssertTrue(restarted.entries[0].isActive)
    }

    func testRemoveDropsRowWithoutSuppressingIdentity() {
        var retention = StickyRetention()
        let proc = makeTracked()

        retention.apply([proc], now: t0)
        retention.remove(proc.identity)  // kill completed

        XCTAssertTrue(retention.entries.isEmpty)
        XCTAssertTrue(retention.acknowledged.isEmpty)

        // A process that survived the kill and keeps misbehaving shows again.
        retention.apply([proc], now: t1)
        XCTAssertEqual(retention.entries.count, 1)
        XCTAssertTrue(retention.entries[0].isActive)
    }

    func testClearKeepsSuppressionWhileProcessStaysMisbehaving() {
        var retention = StickyRetention()
        let alpha = makeTracked(identity: "4242@start-a", pid: 4242, startedAt: "start-a")
        let beta = makeTracked(identity: "4243@start-b", pid: 4243, startedAt: "start-b")

        retention.apply([alpha, beta], now: t0)
        retention.acknowledge(alpha.identity)
        retention.clear()

        XCTAssertTrue(retention.entries.isEmpty)
        XCTAssertEqual(retention.acknowledged, [alpha.identity])

        retention.apply([alpha, beta], now: t1)
        XCTAssertEqual(retention.entries.map(\.identity), [beta.identity])
    }

    func testDisableRetentionDropsResolvedKeepsActive() {
        var retention = StickyRetention()
        let alpha = makeTracked(identity: "alpha")
        let beta = makeTracked(identity: "beta")

        // t0: both live — both active. t1: only b live — a becomes resolved.
        retention.apply([alpha, beta], now: t0)
        retention.apply([beta], now: t1)
        XCTAssertEqual(retention.entries.count, 2)

        retention.setEnabled(false)

        XCTAssertEqual(retention.entries.count, 1)
        XCTAssertEqual(retention.entries[0].identity, "beta")
        XCTAssertTrue(retention.entries[0].isActive)
        XCTAssertFalse(retention.isEnabled)
    }

    func testReEnableDropsNothingAndFlipsFlagOnly() {
        var retention = StickyRetention()
        let proc = makeTracked(identity: "a")

        retention.apply([proc], now: t0)   // active
        retention.apply([], now: t1)      // resolved
        retention.setEnabled(false)       // resolved dropped -> a is gone
        XCTAssertTrue(retention.entries.isEmpty)

        retention.setEnabled(true)        // flip only; resolved entries do NOT come back

        XCTAssertTrue(retention.entries.isEmpty)
        XCTAssertTrue(retention.isEnabled)
    }

    func testActiveEntriesSortFirstThenResolved() {
        var retention = StickyRetention()
        let alpha = makeTracked(identity: "alpha")
        let beta = makeTracked(identity: "beta")

        // t0: both active (same timestamp, order not guaranteed).
        retention.apply([alpha, beta], now: t0)
        // t1: only b live — a resolved. Ordering must be: active b (t1), then resolved a (t0).
        retention.apply([beta], now: t1)

        XCTAssertEqual(retention.entries.count, 2)
        XCTAssertEqual(retention.entries[0].identity, "beta")
        XCTAssertTrue(retention.entries[0].isActive)
        XCTAssertEqual(retention.entries[1].identity, "alpha")
        XCTAssertFalse(retention.entries[1].isActive)
    }

    func testIdenticalIdentityInsertNeverDuplicates() {
        var retention = StickyRetention()
        let proc = makeTracked()

        // The same identity twice in one apply must not create duplicate entries.
        retention.apply([proc, proc], now: t0)

        XCTAssertEqual(retention.entries.count, 1)
    }
}
