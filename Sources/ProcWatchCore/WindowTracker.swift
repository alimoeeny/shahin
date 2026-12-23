import Foundation

/// Tracks per-process over-threshold time windows and answers the question
/// "is this process misbehaving?"
///
/// Time, not sample counts: each snapshot speaks for the real time elapsed
/// since the previous snapshot (the first snapshot of a window speaks for one
/// configured interval). A process is misbehaving when, for any enabled
/// metric, the observed window covers `windowSeconds` of real time and at
/// least `fraction` of that time was over the threshold. Slow or skipped
/// scans therefore widen the time a sample stands for instead of silently
/// stretching the window.
///
/// State is keyed by (pid, startedAt) so PID reuse cannot corrupt windows,
/// and processes that exit are dropped. A gap at least as long as the whole
/// window (sleep, a stalled scan) starts a fresh measuring window: nothing
/// observed before the gap counts towards the new one. `reset()` does the
/// same explicitly (the app calls it on wake from sleep).
///
/// Concurrency: a tracker instance is confined to a single isolation domain.
/// In the app it is created on the main actor and then only ever touched on
/// the `ScanScheduler` actor that owns it; the CLI and tests use one
/// synchronously on a single thread. It is never shared across domains, so
/// `@unchecked Sendable` is safe (the confinement is the synchronization).
public final class WindowTracker: @unchecked Sendable {
    public struct Config: Sendable {
        /// CPU percentage above which a process counts as "busy".
        public var cpuThreshold: Double = 90
        /// RSS in kilobytes at/above which a process counts as "heavy".
        /// nil disables the memory criterion.
        public var memoryThresholdKB: Int?
        /// Sliding window in seconds of real time.
        public var windowSeconds: TimeInterval = 180
        /// Required over-threshold fraction of the window (0 < f <= 1).
        public var fraction: Double = 0.9
        /// Nominal sampling interval in seconds. Used only to credit the
        /// first sample of a window (and the first sample after a reset).
        public var interval: TimeInterval = 1.0

        public init(cpuThreshold: Double = 90, memoryThresholdKB: Int? = nil,
                    windowSeconds: TimeInterval = 180, fraction: Double = 0.9,
                    interval: TimeInterval = 1.0) {
            self.cpuThreshold = cpuThreshold
            self.memoryThresholdKB = memoryThresholdKB
            self.windowSeconds = windowSeconds
            self.fraction = fraction
            self.interval = interval
        }
    }

    public struct UpdateResult: Sendable {
        /// Processes whose window met the criterion (worst first).
        public let misbehaving: [TrackedProcess]
        /// All processes currently being tracked (worst first).
        public let tracked: [TrackedProcess]
        /// Sustained flag reasons by offender identity.
        public let flagReasons: [String: FlagReason]
        /// The monitor has not yet observed a full window since start or reset.
        public let isMeasuring: Bool
    }

    /// One observation and the real time it stands for: (start, end].
    struct TimedSample {
        var start: TimeInterval
        var end: TimeInterval
        var over: Bool

        var duration: TimeInterval { end - start }
    }

    struct WindowRecord {
        var pid: Int
        var command: String
        var startedAt: String
        var rssKB: Int
        var cpuPercent: Double
        var cpuWindow: [TimedSample] = []
        var memoryWindow: [TimedSample] = []

        init(snapshot: ProcessSnapshot) {
            self.pid = snapshot.pid
            self.command = snapshot.command
            self.startedAt = snapshot.startedAt
            self.rssKB = snapshot.rssKB
            self.cpuPercent = snapshot.cpuPercent
        }
    }

    private var records: [String: WindowRecord] = [:]
    private var lastUpdateAt: TimeInterval?
    private var measuringSince: TimeInterval?
    private let epsilon = 1e-9

    public let config: Config
    /// The time source. Tests inject a controllable clock; the scheduler
    /// reads the same clock for scan timestamps.
    public let clock: any ProcClock

    public init(config: Config = Config(), clock: any ProcClock = SystemClock()) {
        self.config = config
        self.clock = clock
    }

    /// Update state for one snapshot, crediting the real time elapsed since
    /// the previous update (read from `clock`).
    public func update(snapshot: [ProcessSnapshot]) -> UpdateResult {
        let now = clock.now.timeIntervalSinceReferenceDate
        let elapsed = creditableElapsed(now: now)
        lastUpdateAt = now
        let measuringSince = self.measuringSince ?? (now - elapsed)
        self.measuringSince = measuringSince
        let windowStart = now - config.windowSeconds
        let seenKeys = Set(snapshot.map { $0.identityKey })

        // Drop records for processes that exited.
        records = records.filter { seenKeys.contains($0.key) }

        for process in snapshot {
            var record = records[process.identityKey] ?? WindowRecord(snapshot: process)
            record.rssKB = process.rssKB
            record.cpuPercent = process.cpuPercent

            let cpuOver = process.cpuPercent > config.cpuThreshold
            record.cpuWindow.append(TimedSample(start: now - elapsed, end: now, over: cpuOver))
            trim(&record.cpuWindow, windowStart: windowStart)

            if let memoryThreshold = config.memoryThresholdKB {
                let memoryOver = process.rssKB >= memoryThreshold
                record.memoryWindow.append(TimedSample(start: now - elapsed, end: now, over: memoryOver))
                trim(&record.memoryWindow, windowStart: windowStart)
            }

            records[process.identityKey] = record
        }

        var flagReasons: [String: FlagReason] = [:]
        let tracked = records.values.compactMap { record -> TrackedProcess? in
            let (tracked, reason) = self.tracked(record)
            // Only show processes with something to actually report: at least
            // one over-threshold sample in the window.
            guard tracked.cpuOver > 0 || tracked.memoryOver > 0 else { return nil }
            flagReasons[tracked.identity] = reason
            return tracked
        }
        .sorted { ($0.worstFraction ?? -1) > ($1.worstFraction ?? -1) }
        return UpdateResult(misbehaving: tracked.filter(\.isMisbehaving), tracked: tracked,
                            flagReasons: flagReasons,
                            isMeasuring: now - measuringSince < config.windowSeconds - epsilon)
    }

    /// Reset all state: the next update starts a fresh measuring window.
    /// Called on wake from sleep (and when re-running a monitor).
    public func reset() {
        records.removeAll()
        lastUpdateAt = nil
        measuringSince = nil
    }

    /// Real time the incoming sample stands for. The first sample of a
    /// window speaks for one nominal interval. A gap at least as long as the
    /// whole window cannot be attributed to any observation: drop everything
    /// and start over (sleep, or a scan stalled longer than the window).
    /// A backward clock step credits nothing rather than negative time.
    private func creditableElapsed(now: TimeInterval) -> TimeInterval {
        guard let last = lastUpdateAt else { return config.interval }
        let elapsed = now - last
        if elapsed >= config.windowSeconds {
            reset()
            return config.interval
        }
        return max(0, elapsed)
    }

    /// Slide the window: drop samples that ended before it, clip the oldest
    /// remaining sample to the window start.
    private func trim(_ window: inout [TimedSample], windowStart: TimeInterval) {
        while let first = window.first, first.end <= windowStart {
            window.removeFirst()
        }
        if let first = window.first, first.start < windowStart {
            window[0].start = windowStart
        }
    }

    private func tracked(_ record: WindowRecord) -> (TrackedProcess, FlagReason?) {
        let memoryEnabled = config.memoryThresholdKB != nil
        let cpuSeconds = record.cpuWindow.reduce(0) { $0 + $1.duration }
        let cpuOverSeconds = record.cpuWindow.reduce(0) { $0 + ($1.over ? $1.duration : 0) }
        let memorySeconds = memoryEnabled ? record.memoryWindow.reduce(0) { $0 + $1.duration } : 0
        let memoryOverSeconds = memoryEnabled ? record.memoryWindow.reduce(0) { $0 + ($1.over ? $1.duration : 0) } : 0

        // Floating-point sums telescope to the window length; allow rounding.
        let fullWindow = config.windowSeconds - epsilon
        let cpuMet = cpuSeconds >= fullWindow && cpuSeconds > 0
            && cpuOverSeconds / cpuSeconds >= config.fraction
        let memoryMet = memoryEnabled && memorySeconds >= fullWindow && memorySeconds > 0
            && memoryOverSeconds / memorySeconds >= config.fraction

        let reason = FlagReason(cpu: cpuMet, memory: memoryMet)
        let process = TrackedProcess(
            identity: "\(record.pid)@\(record.startedAt)",
            pid: record.pid,
            command: record.command,
            startedAt: record.startedAt,
            rssKB: record.rssKB,
            cpuPercent: record.cpuPercent,
            cpuSamples: record.cpuWindow.count,
            cpuOver: record.cpuWindow.filter { $0.over }.count,
            memorySamples: memoryEnabled ? record.memoryWindow.count : 0,
            memoryOver: memoryEnabled ? record.memoryWindow.filter { $0.over }.count : 0,
            isMisbehaving: reason != nil,
            cpuWindowSeconds: cpuSeconds,
            cpuOverSeconds: cpuOverSeconds,
            memoryWindowSeconds: memorySeconds,
            memoryOverSeconds: memoryOverSeconds
        )
        return (process, reason)
    }
}
