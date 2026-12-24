import XCTest
@testable import ProcWatchCore

final class WindowTrackerTests: XCTestCase {

    private func snapshot(pid: Int, cpu: Double, rss: Int = 1024,
                          startedAt: String = "Mon Nov 30 11:25:13 2026",
                          command: String = "/bin/test") -> ProcessSnapshot {
        ProcessSnapshot(pid: pid, ppid: 1, cpuPercent: cpu, rssKB: rss,
                        command: command, startedAt: startedAt)
    }

    /// Tracker plus the controllable clock it reads elapsed time from.
    private func makeTracker(cpuThreshold: Double = 90, memoryKB: Int? = nil,
                             window: TimeInterval = 3, fraction: Double = 0.9,
                             interval: TimeInterval = 1) -> (WindowTracker, TestClock) {
        let clock = TestClock()
        let config = WindowTracker.Config(cpuThreshold: cpuThreshold, memoryThresholdKB: memoryKB,
                                          windowSeconds: window, fraction: fraction, interval: interval)
        return (WindowTracker(config: config, clock: clock), clock)
    }

    /// One update `step` seconds after the previous one (real elapsed time).
    private func track(_ tracker: WindowTracker, _ clock: TestClock,
                       _ snapshot: ProcessSnapshot, step: TimeInterval = 1) -> WindowTracker.UpdateResult {
        clock.advance(step)
        return tracker.update(snapshot: [snapshot])
    }

    private func track(_ tracker: WindowTracker, _ clock: TestClock,
                       _ snapshot: ProcessSnapshot, times: Int) -> WindowTracker.UpdateResult {
        var result = track(tracker, clock, snapshot)
        for _ in 0..<(times - 1) { result = track(tracker, clock, snapshot) }
        return result
    }

    // MARK: - CPU criterion

    func testFullWindowRequiredBeforeFlagging() {
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.5)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    func testOneBadSampleStillCounts() {
        // Window of 10 s, 9 red seconds and 1 green second: 0.9 meets the bar.
        let (tracker, clock) = makeTracker(window: 10, fraction: 0.9)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 9)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        XCTAssertEqual(result.tracked.count, 1)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 10)
        XCTAssertEqual(result.tracked[0].cpuOver, 9)
    }

    func testTooManyBadSamplesFails() {
        // Window of 10 s, 8 red + 2 green: 0.8 < 0.9.
        let (tracker, clock) = makeTracker(window: 10, fraction: 0.9)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 8)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
    }

    func testWindowSlidesSoOldSamplesDropOff() {
        // Window of 3 s: 3 red seconds flag; one green second slides the
        // oldest red out.
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.9)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 4)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        XCTAssertEqual(result.tracked[0].cpuSamples, 3)
        XCTAssertEqual(result.tracked[0].cpuOver, 2)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
    }

    func testProcessExitingDropsRecord() {
        let (tracker, clock) = makeTracker(window: 2, fraction: 0.5)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 2)
        clock.advance(1)
        let result = tracker.update(snapshot: [snapshot(pid: 2, cpu: 5)])
        XCTAssertTrue(result.tracked.allSatisfy { $0.pid != 1 })
    }

    func testPidReuseDoesNotInheritWindow() {
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.5)
        _ = track(tracker, clock, snapshot(pid: 7, cpu: 95, startedAt: "Mon Nov 30 11:25:13 2026"), times: 2)
        // Same pid, different start time: a new process, window must reset.
        let result = track(
            tracker, clock,
            snapshot(pid: 7, cpu: 95, startedAt: "Tue Dec 01 12:00:00 2026")
        )
        XCTAssertEqual(result.tracked.count, 1)
        XCTAssertEqual(result.tracked[0].cpuSamples, 1)
        XCTAssertEqual(result.tracked[0].startedAt, "Tue Dec 01 12:00:00 2026")
    }

    func testBelowThresholdProcessIsNotTracked() {
        let (tracker, clock) = makeTracker(window: 2, fraction: 0.5)
        let result = track(tracker, clock, snapshot(pid: 3, cpu: 50), times: 5)
        XCTAssertTrue(result.tracked.isEmpty)
        XCTAssertTrue(result.misbehaving.isEmpty)
    }

    // MARK: - Real elapsed time (U3)

    func testSlowScanCreditsRealElapsedTime() {
        // A scan that takes 9 s: two observations 9 s apart cover a 10 s
        // window. Sample counting would have needed ten updates.
        let (tracker, clock) = makeTracker(window: 10, fraction: 0.9)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95), step: 9)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 2)
        XCTAssertEqual(result.tracked[0].cpuOver, 2)
        XCTAssertEqual(result.tracked[0].cpuWindowSeconds, 10, accuracy: 1e-6)
        XCTAssertEqual(result.tracked[0].cpuOverSeconds, 10, accuracy: 1e-6)
    }

    func testTimeFractionNotSampleFractionDecides() {
        // 2 red samples + 1 green sample = 2/3 of samples, but the red
        // observations stand for 9 of 10 real seconds: flagged. One more
        // green second slides red time out: 8/10 < 0.9, unflagged.
        let (tracker, clock) = makeTracker(window: 10, fraction: 0.9)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), step: 8)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1)) // 9 s observed, window not full
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 3)
        XCTAssertEqual(result.tracked[0].cpuOver, 2)
        XCTAssertEqual(result.tracked[0].cpuFraction ?? 0, 0.9, accuracy: 1e-6)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 50))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuFraction ?? 0, 0.8, accuracy: 1e-6)
    }

    func testWindowSlidesByTimeNotSampleCount() {
        // Irregular cadence: a 2 s gap still slides exactly 2 s of old
        // observations out of a 3 s window.
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.9)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 3)
        // t=3: full window of red. A green sample 2 s later leaves only 1 s
        // of red in (t-3, t]: 1/3 < 0.9.
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 50), step: 2)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuWindowSeconds, 3, accuracy: 1e-6)
        XCTAssertEqual(result.tracked[0].cpuOverSeconds, 1, accuracy: 1e-6)
    }

    func testFirstSampleCreditedNominalInterval() {
        // --once semantics: with window <= interval a single observation can
        // fill the window.
        let (tracker, clock) = makeTracker(window: 1, fraction: 0.9)
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    // MARK: - Sleep / wake and resets

    func testLongGapStartsFreshWindow() {
        // A gap at least as long as the whole window (sleep, stalled scan):
        // pre-gap observations must not combine with post-gap ones.
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.9)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 2)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), step: 3)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 1)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 2)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    func testResetStartsFreshWindow() {
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.9)
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 3)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        tracker.reset()
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 1)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 2)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    func testBackwardClockStepCreditsNoTime() {
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.9)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 95), times: 2)
        clock.set(clock.now.addingTimeInterval(-5))
        var result = track(tracker, clock, snapshot(pid: 1, cpu: 95), step: 0)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuWindowSeconds, 2, accuracy: 1e-6)
        result = track(tracker, clock, snapshot(pid: 1, cpu: 95))
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    func testMeasuringEndsEvenWithNoOffendersAndRestartsAfterResetOrGap() {
        let (tracker, clock) = makeTracker(window: 3)
        func scan(after seconds: TimeInterval) -> WindowTracker.UpdateResult {
            clock.advance(seconds)
            return tracker.update(snapshot: [])
        }

        XCTAssertTrue(scan(after: 0).isMeasuring)
        XCTAssertTrue(scan(after: 1).isMeasuring)
        XCTAssertFalse(scan(after: 1).isMeasuring)
        XCTAssertTrue(scan(after: 3).isMeasuring)
        XCTAssertFalse(scan(after: 2).isMeasuring)

        tracker.reset()
        XCTAssertTrue(scan(after: 0).isMeasuring)
        XCTAssertFalse(scan(after: 2).isMeasuring)
    }

    // MARK: - Memory criterion

    func testMemoryCriterionDisabledByDefault() {
        let (tracker, clock) = makeTracker(window: 3, fraction: 0.5)
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 95, rss: 10_000_000), times: 3)
        XCTAssertEqual(result.tracked[0].memorySamples, 0)
        XCTAssertEqual(result.tracked[0].memoryOver, 0)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1)) // CPU criterion only
    }

    func testMemoryCriterionFlagsHeavyProcess() {
        // 8 MB RSS threshold, 10 MB RSS process.
        let (tracker, clock) = makeTracker(cpuThreshold: 99, memoryKB: 8192, window: 3, fraction: 0.9)
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 50, rss: 10_000), times: 3)
        XCTAssertEqual(result.tracked[0].memorySamples, 3)
        XCTAssertEqual(result.tracked[0].memoryOver, 3)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertFalse(result.tracked.contains { $0.pid == 1 && $0.cpuOver > 0 })
    }

    func testMemoryCriterionBelowThresholdNotMisbehaving() {
        let (tracker, clock) = makeTracker(cpuThreshold: 50, memoryKB: 8192, window: 3, fraction: 0.9)
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 40, rss: 4096), times: 3)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertTrue(result.tracked.isEmpty) // nothing over-threshold → not shown
    }

    func testFlagCaptionsComeFromTheWindowAndStayOnResolvedRows() {
        let limit = AppDetectionSettings.defaultMemoryLimitKB
        let (tracker, clock) = makeTracker(memoryKB: limit, window: 3)
        let cpu = snapshot(pid: 1, cpu: 95, rss: limit - 1)
        let memory = snapshot(pid: 2, cpu: 20, rss: limit)
        let both = snapshot(pid: 3, cpu: 95, rss: limit)
        let spike = snapshot(pid: 4, cpu: 95, rss: limit)
        let quiet = snapshot(pid: 4, cpu: 20, rss: limit - 1)
        var retention = StickyRetention()

        let initial = tracker.update(snapshot: [cpu, memory, both, quiet])
        XCTAssertTrue(initial.isMeasuring)
        XCTAssertTrue(initial.flagReasons.isEmpty)
        clock.advance(1)
        _ = tracker.update(snapshot: [cpu, memory, both, quiet])
        clock.advance(1)
        let result = tracker.update(snapshot: [cpu, memory, both, spike])
        XCTAssertFalse(result.isMeasuring)
        XCTAssertEqual(result.flagReasons, [cpu.identityKey: .cpu, memory.identityKey: .memory,
                                            both.identityKey: .cpuAndMemory])
        retention.apply(ScanOutcome(snapshot: [cpu, memory, both, spike], result: result, scannedAt: clock.now))
        func caption(for pid: Int) -> String? {
            retention.entries.first(where: { $0.pid == pid })?.flagReason?.caption
        }
        XCTAssertEqual(caption(for: 1), "high CPU")
        XCTAssertEqual(caption(for: 2), "high memory")
        XCTAssertEqual(caption(for: 3), "high CPU and high memory")
        XCTAssertNil(caption(for: 4))

        clock.advance(1)
        // Same identity is still active, but now only CPU meets the criterion.
        // Its instantaneous values look identical to pid 1, whose reason was always CPU.
        let cooledMemory = snapshot(pid: 3, cpu: 95, rss: limit - 1)
        let cooled = tracker.update(snapshot: [cooledMemory])
        retention.apply(ScanOutcome(snapshot: [cooledMemory], result: cooled, scannedAt: clock.now))
        XCTAssertEqual(caption(for: 3), "high CPU")
        XCTAssertEqual(retention.entries.first { $0.pid == 3 }?.isActive, true)
        XCTAssertEqual(caption(for: 2), "high memory")
        XCTAssertEqual(retention.entries.first { $0.pid == 2 }?.isActive, false)
    }

    func testMemoryCriterionUsesRealTimeToo() {
        let (tracker, clock) = makeTracker(cpuThreshold: 99, memoryKB: 8192, window: 10, fraction: 0.9)
        _ = track(tracker, clock, snapshot(pid: 1, cpu: 50, rss: 10_000))
        let result = track(tracker, clock, snapshot(pid: 1, cpu: 50, rss: 10_000), step: 9)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].memorySamples, 2)
        XCTAssertEqual(result.tracked[0].memoryWindowSeconds, 10, accuracy: 1e-6)
        let cooled = snapshot(pid: 1, cpu: 50, rss: 4096)
        let stillFlagged = track(tracker, clock, cooled)
        XCTAssertEqual(stillFlagged.flagReasons[cooled.identityKey], .memory) // 9 of 10 s at/above limit
        XCTAssertTrue(track(tracker, clock, cooled).flagReasons.isEmpty)
    }

}

// MARK: - Helpers

private extension WindowTracker.UpdateResult {
    func isMisbehavingFor(pid: Int) -> Bool {
        misbehaving.contains { $0.pid == pid }
    }
}
