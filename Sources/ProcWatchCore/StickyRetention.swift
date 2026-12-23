import Foundation

/// Retains resolved offenders so the list stays stable as processes drop
/// below threshold. Toggleable: when disabled, resolved entries disappear
/// immediately and the list shows live offenders only.
public struct StickyRetention {
    public struct Entry: Equatable, Identifiable, Sendable {
        public let identity: String
        public var pid: Int
        public var command: String
        public var startedAt: String
        public var firstSeenAt: Date
        public var lastActiveAt: Date
        public var isActive: Bool
        public var rssKB: Int
        public var cpuPercent: Double
        /// Last sustained reason, preserved when the row resolves.
        public var flagReason: FlagReason?
        /// Convenience handle: the entry's stable identity key.
        public var id: String { identity }

        public init(identity: String, pid: Int, command: String, startedAt: String,
                    firstSeenAt: Date, lastActiveAt: Date, isActive: Bool,
                    rssKB: Int, cpuPercent: Double, flagReason: FlagReason? = nil) {
            self.identity = identity
            self.pid = pid
            self.command = command
            self.startedAt = startedAt
            self.firstSeenAt = firstSeenAt
            self.lastActiveAt = lastActiveAt
            self.isActive = isActive
            self.rssKB = rssKB
            self.cpuPercent = cpuPercent
            self.flagReason = flagReason
        }
    }

    public private(set) var entries: [Entry] = []
    public private(set) var isEnabled: Bool

    /// Identities (pid + start time) acknowledged while still misbehaving.
    /// They are hidden from `entries` and must not light the menubar icon for
    /// as long as they keep misbehaving. An identity is forgotten as soon as
    /// it leaves the misbehaving list (it recovered or exited), so a later
    /// re-flag shows up as new. In-memory only: never persisted, so a restart
    /// forgets every acknowledgement. Keyed by identity, not command, so other
    /// processes with the same name are unaffected.
    public private(set) var acknowledged: Set<String> = []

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
    /// or are dropped (when retention is off). Acknowledged identities are
    /// skipped while they stay misbehaving and forgotten once they leave it.
    public mutating func apply(_ result: WindowTracker.UpdateResult, now: Date = Date()) {
        apply(result.misbehaving, now: now, flagReasons: result.flagReasons)
    }

    public mutating func apply(_ misbehaving: [TrackedProcess], now: Date = Date()) {
        apply(misbehaving, now: now, flagReasons: [:])
    }

    private mutating func apply(_ misbehaving: [TrackedProcess], now: Date,
                                flagReasons: [String: FlagReason]) {
        let live = Set(misbehaving.map { $0.identity })

        // Forget acknowledgements for processes that recovered or exited:
        // only identities still misbehaving stay suppressed.
        acknowledged.formIntersection(live)

        for proc in misbehaving where !acknowledged.contains(proc.identity) {
            if let idx = entries.firstIndex(where: { $0.identity == proc.identity }) {
                var entry = entries[idx]
                entry.pid = proc.pid
                entry.command = proc.command
                entry.startedAt = proc.startedAt
                entry.rssKB = proc.rssKB
                entry.cpuPercent = proc.cpuPercent
                entry.flagReason = flagReasons[proc.identity]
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
                    cpuPercent: proc.cpuPercent,
                    flagReason: flagReasons[proc.identity]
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

    /// Hide the entry. When the entry is still active (the process is still
    /// misbehaving), keep it hidden for as long as it stays misbehaving; the
    /// suppression is dropped as soon as it recovers or exits, so a later
    /// re-flag shows up as new. Acknowledging an already-resolved entry only
    /// removes it — the process has recovered, so nothing is suppressed.
    public mutating func acknowledge(_ identity: String) {
        let wasActive = entries.contains { $0.identity == identity && $0.isActive }
        entries.removeAll { $0.identity == identity }
        if wasActive {
            acknowledged.insert(identity)
        }
    }

    /// Drop the entry without suppressing the identity. Used when a kill
    /// completes: the row goes away without another click, and a process that
    /// somehow survives the kill and keeps misbehaving is shown again honestly.
    public mutating func remove(_ identity: String) {
        entries.removeAll { $0.identity == identity }
    }

    /// Clears retained entries. Acknowledgement suppression is independent of
    /// the retained list and survives until the process recovers or exits.
    public mutating func clear() {
        entries.removeAll()
    }
}
