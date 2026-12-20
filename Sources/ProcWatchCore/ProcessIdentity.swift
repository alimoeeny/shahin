import Foundation

/// Guards against PID reuse: a signal is only safe if `pid` still carries the
/// same start time (`lstart`) it had when the user picked the process.
public enum ProcessIdentity {
    public static let changedMessage = "process changed, not killed"

    /// Split a `pid@lstart` identity key. The lstart part may contain spaces/colons,
    /// so split on the first "@" only.
    public static func parse(_ identity: String) -> (pid: Int, startedAt: String)? {
        guard let at = identity.firstIndex(of: "@"),
              let pid = Int(identity[identity.startIndex..<at]) else { return nil }
        return (pid, String(identity[identity.index(after: at)...]))
    }

    /// True iff `snapshots` contains `pid` with exactly the expected start time.
    public static func matches(pid: Int, startedAt: String, in snapshots: [ProcessSnapshot]) -> Bool {
        guard !startedAt.isEmpty else { return false }
        return snapshots.contains { $0.pid == pid && $0.startedAt == startedAt }
    }

    /// Re-collects the process table via `collect` and verifies identity.
    /// A collection failure counts as "cannot verify" => false (never signal).
    public static func verify(pid: Int, startedAt: String,
                              collect: () throws -> [ProcessSnapshot]) -> Bool {
        guard let snapshots = try? collect() else { return false }
        return matches(pid: pid, startedAt: startedAt, in: snapshots)
    }
}
