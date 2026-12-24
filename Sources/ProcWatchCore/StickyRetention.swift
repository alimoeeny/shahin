import Foundation

/// Retains resolved offenders so the list stays stable as processes drop
/// below threshold. Toggleable: when disabled, resolved entries disappear
/// immediately and the list shows live offenders only.
public struct StickyRetention {
    private static let resolvedLifetime: TimeInterval = 3600
    private static let resolvedLimit = 20
    private static let killFailureLifetime: TimeInterval = 8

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
        public fileprivate(set) var resolvedAt: Date?
        public fileprivate(set) var killFailure: KillFailureNotice?

        public func resolutionAge(at now: Date) -> String? {
            guard let resolvedAt else { return nil }
            let seconds = max(0, Int(now.timeIntervalSince(resolvedAt)))
            if seconds < 5 { return "just now" }
            if seconds < 60 { return "\(seconds)s ago" }
            return "\(seconds / 60)m ago"
        }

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

    public struct KillFailureNotice: Equatable, Sendable {
        public let reason: ProcessKiller.Failure
        fileprivate let at: Date
    }

    public private(set) var entries: [Entry] = []
    public private(set) var isEnabled: Bool

    /// Identities (pid + start time) acknowledged while still misbehaving.
    /// They are hidden from `entries` and must not light the menubar icon for
    /// as long as they keep misbehaving. An identity is forgotten when it
    /// exits or a full measuring window shows it no longer misbehaves.
    /// In-memory only: never persisted, so a restart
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

    /// An empty offender list during warm-up is not proof of recovery. Only
    /// forget identities absent from the process table until measurement ends.
    public mutating func apply(_ outcome: ScanOutcome) {
        let result = outcome.result
        let live = Set(result.misbehaving.map(\.identity))
        acknowledged.formIntersection(result.isMeasuring
            ? Set(outcome.snapshot.map(\.identityKey)) : live)
        updateRows(result.misbehaving, now: outcome.scannedAt, flagReasons: result.flagReasons)
    }

    /// Apply a fully measured offender list.
    public mutating func apply(_ misbehaving: [TrackedProcess], now: Date = Date()) {
        acknowledged.formIntersection(Set(misbehaving.map(\.identity)))
        updateRows(misbehaving, now: now, flagReasons: [:])
    }

    /// The old measurements no longer drive the live list. This is not a
    /// scan, so it says nothing about whether acknowledged identities exited.
    public mutating func resetMeasurements(now: Date = Date()) {
        updateRows([], now: now, flagReasons: [:])
    }

    private mutating func updateRows(_ misbehaving: [TrackedProcess], now: Date,
                                     flagReasons: [String: FlagReason]) {
        prune(now: now)
        let live = Set(misbehaving.map(\.identity))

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
                entry.resolvedAt = nil
                entry.isActive = true
                if entries[idx].isActive {
                    entries[idx] = entry
                } else {
                    // Reactivated rows join the end of the active group.
                    entries.remove(at: idx)
                    entries.append(entry)
                }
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

        guard isEnabled else {
            entries.removeAll { !live.contains($0.identity) }
            return
        }
        for idx in entries.indices where entries[idx].isActive && !live.contains(entries[idx].identity) {
            entries[idx].isActive = false
            entries[idx].resolvedAt = now
        }

        // Stable partition: active rows keep their places relative to each other.
        let active = entries.filter(\.isActive)
        var resolved = entries.filter { !$0.isActive }
        if resolved.count > Self.resolvedLimit {
            let newest = resolved.sorted { ($0.resolvedAt ?? .distantPast) > ($1.resolvedAt ?? .distantPast) }
            let keep = Set(newest.prefix(Self.resolvedLimit).map(\.identity))
            resolved.removeAll { !keep.contains($0.identity) }
        }
        entries = active + resolved
    }

    /// Time-based housekeeping also runs when collection stalls or fails.
    public mutating func prune(now: Date = Date()) {
        entries.removeAll { entry in
            guard let resolvedAt = entry.resolvedAt else { return false }
            return now.timeIntervalSince(resolvedAt) >= Self.resolvedLifetime
        }
        for idx in entries.indices {
            if let failure = entries[idx].killFailure,
               now.timeIntervalSince(failure.at) >= Self.killFailureLifetime {
                entries[idx].killFailure = nil
            }
        }
    }

    public mutating func recordKillFailure(_ reason: ProcessKiller.Failure, for identity: String,
                                          now: Date = Date()) {
        guard let idx = entries.firstIndex(where: { $0.identity == identity }) else { return }
        entries[idx].killFailure = KillFailureNotice(reason: reason, at: now)
    }

    public mutating func clearKillFailure(for identity: String) {
        guard let idx = entries.firstIndex(where: { $0.identity == identity }) else { return }
        entries[idx].killFailure = nil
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
