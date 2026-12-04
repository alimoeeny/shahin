import Foundation

/// Tracks per-process over-threshold sample windows and answers the question
/// "is this process misbehaving?"
///
/// A process is misbehaving when, for any enabled metric, it has accumulated a
/// full window of samples and the fraction of those samples that met the
/// threshold meets `--fraction`. State is keyed by (pid, startedAt) so PID
/// reuse cannot corrupt windows, and processes that exit are dropped.
public final class WindowTracker {
    public struct Config: Sendable {
        /// CPU percentage above which a process counts as "busy".
        public var cpuThreshold: Double = 90
        /// RSS in kilobytes at/above which a process counts as "heavy".
        /// nil disables the memory criterion.
        public var memoryThresholdKB: Int?
        /// Sliding window in seconds.
        public var windowSeconds: TimeInterval = 180
        /// Required over-threshold fraction of the window (0 < f <= 1).
        public var fraction: Double = 0.9
        /// Sampling interval in seconds.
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

        /// Number of samples a full window contains.
        public var windowSamples: Int {
            max(1, Int((windowSeconds / interval).rounded(.up)))
        }
    }

    public struct UpdateResult: Sendable {
        /// Processes whose window met the criterion (worst first).
        public let misbehaving: [TrackedProcess]
        /// All processes currently being tracked (worst first).
        public let tracked: [TrackedProcess]
    }

    struct WindowRecord {
        var pid: Int
        var command: String
        var startedAt: String
        var rssKB: Int
        var cpuPercent: Double
        var cpuWindow: [Bool] = []
        var memoryWindow: [Bool] = []

        init(snapshot: ProcessSnapshot) {
            self.pid = snapshot.pid
            self.command = snapshot.command
            self.startedAt = snapshot.startedAt
            self.rssKB = snapshot.rssKB
            self.cpuPercent = snapshot.cpuPercent
        }
    }

    private var records: [String: WindowRecord] = [:]

    public let config: Config

    public init(config: Config = Config()) {
        self.config = config
    }

    /// Update state for one snapshot.
    /// - Parameters:
    ///   - snapshot: the processes as seen this interval
    ///   - interval: elapsed seconds since the previous sample (defaults to
    ///     the configured interval)
    public func update(snapshot: [ProcessSnapshot], interval: TimeInterval? = nil) -> UpdateResult {
        let windowSamples = config.windowSamples
        let seenKeys = Set(snapshot.map { $0.identityKey })

        // Drop records for processes that exited.
        records = records.filter { seenKeys.contains($0.key) }

        for process in snapshot {
            var record = records[process.identityKey] ?? WindowRecord(snapshot: process)
            record.rssKB = process.rssKB
            record.cpuPercent = process.cpuPercent

            let cpuOver = process.cpuPercent > config.cpuThreshold
            record.cpuWindow.append(cpuOver)

            if let memoryThreshold = config.memoryThresholdKB {
                let memoryOver = process.rssKB >= memoryThreshold
                record.memoryWindow.append(memoryOver)
            }

            if record.cpuWindow.count > windowSamples {
                record.cpuWindow.removeFirst(record.cpuWindow.count - windowSamples)
            }
            if record.memoryWindow.count > windowSamples {
                record.memoryWindow.removeFirst(record.memoryWindow.count - windowSamples)
            }

            records[process.identityKey] = record
        }

        let tracked = records.values.compactMap { record -> TrackedProcess? in
            let tracked = self.tracked(record, windowSamples: windowSamples)
            // Only show processes with something to actually report: at least
            // one over-threshold sample in the window.
            guard tracked.cpuOver > 0 || tracked.memoryOver > 0 else { return nil }
            return tracked
        }
        .sorted { ($0.worstFraction ?? -1) > ($1.worstFraction ?? -1) }
        let misbehaving = tracked.filter { $0.isMisbehaving }
        return UpdateResult(misbehaving: misbehaving, tracked: tracked)
    }

    private func tracked(_ record: WindowRecord, windowSamples: Int) -> TrackedProcess {
        let cpuOver = record.cpuWindow.count { $0 }
        let memoryOver = record.memoryWindow.count { $0 }
        let memoryEnabled = config.memoryThresholdKB != nil

        let cpuMet = record.cpuWindow.count >= windowSamples
            && Double(cpuOver) / Double(record.cpuWindow.count) >= config.fraction
        let memoryMet = memoryEnabled
            && record.memoryWindow.count >= windowSamples
            && Double(memoryOver) / Double(record.memoryWindow.count) >= config.fraction

        return TrackedProcess(
            identity: "\(record.pid)@\(record.startedAt)",
            pid: record.pid,
            command: record.command,
            startedAt: record.startedAt,
            rssKB: record.rssKB,
            cpuPercent: record.cpuPercent,
            cpuSamples: record.cpuWindow.count,
            cpuOver: cpuOver,
            memorySamples: memoryEnabled ? record.memoryWindow.count : 0,
            memoryOver: memoryEnabled ? memoryOver : 0,
            isMisbehaving: cpuMet || memoryMet
        )
    }

    /// Reset all state (e.g. when re-running a monitor).
    public func reset() {
        records.removeAll()
    }
}
