import XCTest
@testable import ProcWatchCore

final class WindowTrackerTests: XCTestCase {

    private func snapshot(pid: Int, cpu: Double, rss: Int = 1024,
                          startedAt: String = "Mon Nov 30 11:25:13 2026",
                          command: String = "/bin/test") -> ProcessSnapshot {
        ProcessSnapshot(pid: pid, ppid: 1, cpuPercent: cpu, rssKB: rss,
                        command: command, startedAt: startedAt)
    }

    private func config(cpuThreshold: Double = 90, memoryKB: Int? = nil,
                        window: TimeInterval = 3, fraction: Double = 0.9,
                        interval: TimeInterval = 1) -> WindowTracker.Config {
        WindowTracker.Config(cpuThreshold: cpuThreshold, memoryThresholdKB: memoryKB,
                             windowSeconds: window, fraction: fraction, interval: interval)
    }

    private func track(_ tracker: WindowTracker, _ snapshot: ProcessSnapshot) -> WindowTracker.UpdateResult {
        tracker.update(snapshot: [snapshot], interval: 1)
    }

    private func track(_ tracker: WindowTracker, _ snapshot: ProcessSnapshot,
                       _ times: Int) -> WindowTracker.UpdateResult {
        var result = track(tracker, snapshot)
        for _ in 0..<(times - 1) { result = track(tracker, snapshot) }
        return result
    }

    // MARK: - CPU criterion

    func testFullWindowRequiredBeforeFlagging() {
        let tracker = WindowTracker(config: config(window: 3, fraction: 0.5))
        var result = track(tracker, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        result = track(tracker, snapshot(pid: 1, cpu: 95))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        result = track(tracker, snapshot(pid: 1, cpu: 95))
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
    }

    func testOneBadSampleStillCounts() {
        // Window of 10, 9 red samples and 1 bad: 0.9 meets the bar.
        let tracker = WindowTracker(config: config(window: 10, fraction: 0.9))
        var result = track(tracker, snapshot(pid: 1, cpu: 95), 9)
        result = track(tracker, snapshot(pid: 1, cpu: 50))
        XCTAssertEqual(result.tracked.count, 1)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertEqual(result.tracked[0].cpuSamples, 10)
        XCTAssertEqual(result.tracked[0].cpuOver, 9)
    }

    func testTooManyBadSamplesFails() {
        // Window of 10, 8 red + 2 bad: 0.8 < 0.9.
        let tracker = WindowTracker(config: config(window: 10, fraction: 0.9))
        var result = track(tracker, snapshot(pid: 1, cpu: 95), 8)
        result = track(tracker, snapshot(pid: 1, cpu: 50))
        result = track(tracker, snapshot(pid: 1, cpu: 50))
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
    }

    func testWindowSlidesSoOldSamplesDropOff() {
        // Window of 3: 4 reds flag; one bad sample slides the oldest red out.
        let tracker = WindowTracker(config: config(window: 3, fraction: 0.9))
        var result = track(tracker, snapshot(pid: 1, cpu: 95), 4)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        result = track(tracker, snapshot(pid: 1, cpu: 50))
        XCTAssertEqual(result.tracked[0].cpuSamples, 3)
        XCTAssertEqual(result.tracked[0].cpuOver, 2)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
    }

    func testProcessExitingDropsRecord() {
        let tracker = WindowTracker(config: config(window: 2, fraction: 0.5))
        _ = track(tracker, snapshot(pid: 1, cpu: 95), 2)
        let result = tracker.update(snapshot: [snapshot(pid: 2, cpu: 5)], interval: 1)
        XCTAssertTrue(result.tracked.allSatisfy { $0.pid != 1 })
    }

    func testPidReuseDoesNotInheritWindow() {
        let tracker = WindowTracker(config: config(window: 3, fraction: 0.5))
        _ = track(tracker, snapshot(pid: 7, cpu: 95, startedAt: "Mon Nov 30 11:25:13 2026"), 2)
        // Same pid, different start time: a new process, window must reset.
        let result = track(
            tracker,
            snapshot(pid: 7, cpu: 95, startedAt: "Tue Dec 01 12:00:00 2026")
        )
        XCTAssertEqual(result.tracked.count, 1)
        XCTAssertEqual(result.tracked[0].cpuSamples, 1)
        XCTAssertEqual(result.tracked[0].startedAt, "Tue Dec 01 12:00:00 2026")
    }

    func testBelowThresholdProcessIsNotTracked() {
        let tracker = WindowTracker(config: config(window: 2, fraction: 0.5))
        let result = track(tracker, snapshot(pid: 3, cpu: 50), 5)
        XCTAssertTrue(result.tracked.isEmpty)
        XCTAssertTrue(result.misbehaving.isEmpty)
    }

    // MARK: - Memory criterion

    func testMemoryCriterionDisabledByDefault() {
        let tracker = WindowTracker(config: config(window: 3, fraction: 0.5))
        let result = track(tracker, snapshot(pid: 1, cpu: 95, rss: 10_000_000), 3)
        XCTAssertEqual(result.tracked[0].memorySamples, 0)
        XCTAssertEqual(result.tracked[0].memoryOver, 0)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1)) // CPU criterion only
    }

    func testMemoryCriterionFlagsHeavyProcess() {
        // 8 MB RSS threshold, 10 MB RSS process.
        let tracker = WindowTracker(config: config(
            cpuThreshold: 99, memoryKB: 8192, window: 3, fraction: 0.9
        ))
        let result = track(tracker, snapshot(pid: 1, cpu: 50, rss: 10_000), 3)
        XCTAssertEqual(result.tracked[0].memorySamples, 3)
        XCTAssertEqual(result.tracked[0].memoryOver, 3)
        XCTAssertTrue(result.isMisbehavingFor(pid: 1))
        XCTAssertFalse(result.tracked.contains { $0.pid == 1 && $0.cpuOver > 0 })
    }

    func testMemoryCriterionBelowThresholdNotMisbehaving() {
        let tracker = WindowTracker(config: config(
            cpuThreshold: 50, memoryKB: 8192, window: 3, fraction: 0.9
        ))
        let result = track(tracker, snapshot(pid: 1, cpu: 40, rss: 4096), 3)
        XCTAssertFalse(result.isMisbehavingFor(pid: 1))
        XCTAssertTrue(result.tracked.isEmpty) // nothing over-threshold → not shown
    }

}

// MARK: - Helpers

private extension WindowTracker.UpdateResult {
    func isMisbehavingFor(pid: Int) -> Bool {
        misbehaving.contains { $0.pid == pid }
    }
}
