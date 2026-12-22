import Foundation

/// Turns the current set of misbehaving processes into a passive/active icon state.
///
/// Whitelisted processes never raise the icon — they are still listed in the
/// offender window, but no alert is produced for them. Acknowledged processes
/// (see `StickyRetention.acknowledged`) are hidden entirely while they stay
/// misbehaving, so they do not raise the icon either.
public enum MenubarState {
    /// True iff at least one of the given processes is neither whitelisted,
    /// acknowledged, nor already resolved into a black hole — see
    /// `Whitelist.key(for:)`. `acknowledged` holds process identities
    /// (pid + start time), not command keys.
    public static func isActive(misbehaving: [TrackedProcess],
                                whitelisted: Set<String>,
                                acknowledged: Set<String> = []) -> Bool {
        misbehaving.contains { proc in
            !whitelisted.contains(Whitelist.key(for: proc.command))
                && !acknowledged.contains(proc.identity)
        }
    }
}
