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
/// Each metric keeps the real time observed in the sliding window and how
/// much of that time was over the threshold; the fraction of those times is
/// what decides `isMisbehaving`. `samples`/`over` remain as observation
/// counts for display and scripting.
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

    /// Real seconds observed in the CPU window (capped at the window length).
    public var cpuWindowSeconds: Double
    /// Of those, seconds spent over the CPU threshold.
    public var cpuOverSeconds: Double
    /// Real seconds observed in the memory window (0 when memory is disabled).
    public var memoryWindowSeconds: Double
    /// Of those, seconds at or above the memory threshold.
    public var memoryOverSeconds: Double

    public init(
        identity: String, pid: Int, command: String, startedAt: String, rssKB: Int, cpuPercent: Double,
        cpuSamples: Int, cpuOver: Int, memorySamples: Int, memoryOver: Int, isMisbehaving: Bool,
        cpuWindowSeconds: Double = 0, cpuOverSeconds: Double = 0,
        memoryWindowSeconds: Double = 0, memoryOverSeconds: Double = 0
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
        self.cpuWindowSeconds = cpuWindowSeconds
        self.cpuOverSeconds = cpuOverSeconds
        self.memoryWindowSeconds = memoryWindowSeconds
        self.memoryOverSeconds = memoryOverSeconds
    }

    /// Over-threshold fraction of the observed CPU time (the criterion).
    public var cpuFraction: Double? { cpuWindowSeconds > 0 ? cpuOverSeconds / cpuWindowSeconds : nil }
    /// Over-threshold fraction of the observed memory time (the criterion).
    public var memoryFraction: Double? { memoryWindowSeconds > 0 ? memoryOverSeconds / memoryWindowSeconds : nil }

    /// The highest over-threshold fraction across enabled metrics, for sorting
    /// and headline display.
    public var worstFraction: Double? {
        [cpuFraction, memoryFraction].compactMap { $0 }.max()
    }
}
