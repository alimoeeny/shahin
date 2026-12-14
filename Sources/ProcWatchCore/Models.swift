import Foundation

/// A single point-in-time snapshot of one process.
public struct ProcessSnapshot: Equatable, Sendable {
    public let pid: Int
    public let ppid: Int
    public let terminal: String?
    public let cpuPercent: Double
    public var rssKB: Int
    public let command: String
    /// Raw start-time string as reported by `ps` (e.g. "Mon Nov 30 11:24:50 2026").
    /// Used only as part of the process identity, never parsed.
    public let startedAt: String

    /// Stable identity for a process: PID + start time. PIDs are reused after
    /// a process exits, so PID alone is not a reliable key.
    public var identityKey: String { "\(pid)@\(startedAt)" }

    public init(pid: Int, ppid: Int, cpuPercent: Double, rssKB: Int, command: String, startedAt: String, terminal: String? = nil) {
        self.pid = pid
        self.ppid = ppid
        self.terminal = terminal
        self.cpuPercent = cpuPercent
        self.rssKB = rssKB
        self.command = command
        self.startedAt = startedAt
    }
}

/// A process plus its per-metric window state as tracked by the window tracker.
///
/// Each metric keeps the fraction of the last N samples that were over the
/// threshold. `samples` = samples currently in the window (capped at the full
/// window); `over` = those over threshold.
public struct TrackedProcess: Equatable, Sendable, Codable {
    public let identity: String
    public let pid: Int
    public let command: String
    public let startedAt: String
    public var rssKB: Int
    public var cpuPercent: Double

    /// Samples currently in the CPU window (capped at the full window).
    public var cpuSamples: Int
    /// CPU samples over the CPU threshold.
    public var cpuOver: Int
    /// Samples currently in the memory window (0 when memory is disabled).
    public var memorySamples: Int
    /// Memory samples at or above the memory threshold.
    public var memoryOver: Int
    /// True when any enabled metric met the window criterion.
    public var isMisbehaving: Bool

    public init(
        identity: String, pid: Int, command: String, startedAt: String, rssKB: Int, cpuPercent: Double,
        cpuSamples: Int, cpuOver: Int, memorySamples: Int, memoryOver: Int, isMisbehaving: Bool
    ) {
        self.identity = identity
        self.pid = pid
        self.command = command
        self.startedAt = startedAt
        self.rssKB = rssKB
        self.cpuPercent = cpuPercent
        self.cpuSamples = cpuSamples
        self.cpuOver = cpuOver
        self.memorySamples = memorySamples
        self.memoryOver = memoryOver
        self.isMisbehaving = isMisbehaving
    }

    public var cpuFraction: Double? { cpuSamples == 0 ? nil : Double(cpuOver) / Double(cpuSamples) }
    public var memoryFraction: Double? { memorySamples == 0 ? nil : Double(memoryOver) / Double(memorySamples) }

    /// The highest over-threshold fraction across enabled metrics, for sorting
    /// and headline display.
    public var worstFraction: Double? {
        [cpuFraction, memoryFraction].compactMap { $0 }.max()
    }
}
