import Foundation

/// The set of whitelisted program keys, with the operations the UI needs:
/// a stable listing, add/remove, coverage labels, and persistence.
///
/// A key is a normalized executable basename (see `Whitelist.key(for:)`), so
/// one entry mutes every process with that name. Removing an entry simply
/// stops muting it; the next scan re-evaluates the process honestly.
public struct WhitelistManager: Equatable {
    public private(set) var keys: Set<String>

    public init(keys: Set<String> = []) {
        self.keys = keys
    }

    public init(settings: PersistedSettings) {
        self.keys = settings.whitelist
    }

    /// Every whitelisted key, alphabetically, for a stable on-screen list.
    public var entries: [String] { keys.sorted() }

    public var count: Int { keys.count }

    public func contains(_ key: String) -> Bool { keys.contains(key) }

    public mutating func add(_ key: String) { keys.insert(key) }

    public mutating func remove(_ key: String) { keys.remove(key) }

    /// Flip membership; returns whether the key is whitelisted afterwards.
    @discardableResult
    public mutating func toggle(_ key: String) -> Bool {
        if keys.contains(key) {
            keys.remove(key)
            return false
        }
        keys.insert(key)
        return true
    }

    /// Persist alongside the other user settings.
    public func settings(stickyEnabled: Bool) -> PersistedSettings {
        PersistedSettings(whitelist: keys, stickyEnabled: stickyEnabled)
    }

    /// What the row's whitelist button will cover when adding. Names the key so
    /// the user knows every process with that name is muted (U5).
    public static func addLabel(for key: String) -> String {
        "Whitelist all '\(key)'"
    }

    /// What removing covers, for the remove button and its accessibility label.
    public static func removeLabel(for key: String) -> String {
        "Remove '\(key)' from whitelist"
    }
}