import Foundation

/// Retains resolved offenders so the list stays stable as processes drop
/// below threshold. Toggleable: when disabled, resolved entries disappear
/// immediately and the list shows live offenders only.
public struct StickyRetention {
    public struct Entry: Equatable, Identifiable {
        public let identity: String
        public var pid: Int
        public var command: String
        public var startedAt: String
        public var firstSeenAt: Date
        public var lastActiveAt: Date
        public var isActive: Bool
        public var rssKB: Int
        public var cpuPercent: Double
        /// Convenience handle: the entry's stable identity key.
        public var id: String { identity }

        public init(identity: String, pid: Int, command: String, startedAt: String,
                    firstSeenAt: Date, lastActiveAt: Date, isActive: Bool,
                    rssKB: Int, cpuPercent: Double) {
            self.identity = identity
            self.pid = pid
            self.command = command
            self.startedAt = startedAt
            self.firstSeenAt = firstSeenAt
            self.lastActiveAt = lastActiveAt
            self.isActive = isActive
            self.rssKB = rssKB
            self.cpuPercent = cpuPercent
        }
    }

    public private(set) var entries: [Entry] = []
    public private(set) var isEnabled: Bool

    public init(isEnabled: Bool = true) { self.isEnabled = isEnabled }

    /// Enabling flips the flag only — previously-resolved entries do NOT
    /// resurrect; the next `apply` rebuilds from live offenders. Disabling
    /// drops everything that is not currently active.
    public mutating func setEnabled(_ enabled: Bool) {
        isEnabled = enabled
        if !enabled {
            entries.removeAll { !$0.isActive }
        }
    }

    /// Re-apply the live misbehaving list. Live processes upsert their entry;
    /// entries missing from the list become resolved (when retention is on)
    /// or are dropped (when retention is off).
    public mutating func apply(_ misbehaving: [TrackedProcess], now: Date = Date()) {
        let live = Set(misbehaving.map { $0.identity })

        for proc in misbehaving {
            if let idx = entries.firstIndex(where: { $0.identity == proc.identity }) {
                var entry = entries[idx]
                entry.pid = proc.pid
                entry.command = proc.command
                entry.startedAt = proc.startedAt
                entry.rssKB = proc.rssKB
                entry.cpuPercent = proc.cpuPercent
                entry.lastActiveAt = now
                entry.isActive = true
                entries[idx] = entry
            } else {
                entries.append(Entry(
                    identity: proc.identity,
                    pid: proc.pid,
                    command: proc.command,
                    startedAt: proc.startedAt,
                    firstSeenAt: now,
                    lastActiveAt: now,
                    isActive: true,
                    rssKB: proc.rssKB,
                    cpuPercent: proc.cpuPercent
                ))
            }
        }

        if isEnabled {
            for idx in entries.indices where !live.contains(entries[idx].identity) {
                entries[idx].isActive = false
            }
        } else {
            entries.removeAll { !live.contains($0.identity) }
        }

        entries.sort { first, second in
            if first.isActive != second.isActive { return first.isActive }
            return first.lastActiveAt > second.lastActiveAt
        }
    }

    public mutating func acknowledge(_ identity: String) {
        entries.removeAll { $0.identity == identity }
    }

    public mutating func clear() {
        entries.removeAll()
    }
}
