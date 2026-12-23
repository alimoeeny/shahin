import Foundation

/// The time source for measuring windows. Tests inject a manually advanced
/// clock so elapsed time is exactly what the test says it is; production
/// uses `SystemClock`.
public protocol ProcClock: Sendable {
    var now: Date { get }
}

/// Wall-clock time source used in production.
public struct SystemClock: ProcClock {
    public init() {}
    public var now: Date { Date() }
}
