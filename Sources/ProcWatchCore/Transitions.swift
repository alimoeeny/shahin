/// Pure transitions between the live misbehaving set and the previous tick's set,
/// used to record one flag event per identity transition per tick.
public enum Transitions {
    /// `flagged` = identities in `current` but not in `previous`;
    /// `unflagged` = identities in `previous` but not in `current`.
    public static func diff(previous: Set<String>, current: Set<String>) -> (flagged: Set<String>, unflagged: Set<String>) {
        (current.subtracting(previous), previous.subtracting(current))
    }

    /// The command name to show when an identity drops back below the limit
    /// (U17). An unflagged process has left the misbehaving list, so its name
    /// is recovered from the best available source, in order:
    ///   1. the current snapshot (still running, now below the limit),
    ///   2. a sticky-retained entry (resolved but kept on screen),
    ///   3. the last command we saw it flagged with (it may have exited).
    /// Returns nil only when the identity was never seen, so History never
    /// invents a name.
    public static func unflagCommand(for identity: String,
                                     snapshot: [ProcessSnapshot],
                                     retained: [StickyRetention.Entry],
                                     lastKnown: [String: String]) -> String? {
        if let process = snapshot.first(where: { $0.identityKey == identity }) {
            return process.command
        }
        if let entry = retained.first(where: { $0.identity == identity }) {
            return entry.command
        }
        return lastKnown[identity]
    }
}
