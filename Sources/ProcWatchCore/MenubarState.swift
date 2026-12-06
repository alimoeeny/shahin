import Foundation

/// Turns the current set of misbehaving processes into a passive/active icon state.
///
/// Whitelisted processes never raise the icon — they are still listed in the
/// offender window, but no alert is produced for them.
public enum MenubarState {
    /// True iff at least one of the given processes is neither whitelisted nor
    /// already resolved into a black hole — see `Whitelist.key(for:)`.
    public static func isActive(misbehaving: [TrackedProcess], whitelisted: Set<String>) -> Bool {
        misbehaving.contains { proc in
            !whitelisted.contains(Whitelist.key(for: proc.command))
        }
    }
}
