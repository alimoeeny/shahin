import Foundation

/// In-memory, newest-first event log. Bounded to `maxEntries` entries so a
/// long-running session cannot grow it without limit; the oldest entries are
/// dropped first.
public struct EventLog {
    /// Lifecycle events recorded by the app. Keep in sync with
    /// `docs/superpowers/specs/2026-12-04-menubar-app-design.md`.
    public enum Kind: String, Equatable, Hashable {
        case flag, unflag
        case killRequested, killConfirmed, killDone, killFailed
        case whitelistAdded, whitelistRemoved
        case acknowledged, cleared
    }

    public struct Entry: Equatable {
        public let kind: Kind
        /// Identity of the affected process; nil for list-wide events (e.g. cleared).
        public let identity: String?
        /// Human-readable detail: command name, "SIGTERM", failure reason, etc.
        public let detail: String?
        public let at: Date

        public init(kind: Kind, identity: String? = nil, detail: String? = nil, at: Date = Date()) {
            self.kind = kind
            self.identity = identity
            self.detail = detail
            self.at = at
        }
    }

    public private(set) var entries: [Entry] = []
    public let maxEntries: Int

    public init(maxEntries: Int = 200) {
        self.maxEntries = maxEntries
    }

    public mutating func record(_ kind: Kind, identity: String? = nil, detail: String? = nil, at: Date = Date()) {
        entries.insert(Entry(kind: kind, identity: identity, detail: detail, at: at), at: 0)
        if entries.count > maxEntries {
            entries.removeLast(entries.count - maxEntries)
        }
    }
}
