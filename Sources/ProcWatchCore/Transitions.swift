/// Pure transitions between the live misbehaving set and the previous tick's set,
/// used to record one flag event per identity transition per tick.
public enum Transitions {
    /// `flagged` = identities in `current` but not in `previous`;
    /// `unflagged` = identities in `previous` but not in `current`.
    public static func diff(previous: Set<String>, current: Set<String>) -> (flagged: Set<String>, unflagged: Set<String>) {
        (current.subtracting(previous), previous.subtracting(current))
    }
}
