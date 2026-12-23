import Foundation

/// The published result of one completed background scan.
public struct ScanOutcome: Sendable {
    /// The process table as collected.
    public let snapshot: [ProcessSnapshot]
    /// Tracker state after crediting this scan's real elapsed time.
    public let result: WindowTracker.UpdateResult
    /// When the scan finished (from the tracker's clock).
    public let scannedAt: Date

    public init(snapshot: [ProcessSnapshot], result: WindowTracker.UpdateResult, scannedAt: Date) {
        self.snapshot = snapshot
        self.result = result
        self.scannedAt = scannedAt
    }
}

/// Runs process scans off the main actor, one at a time.
///
/// `tick()` is called on the timer cadence. If a scan is still running the
/// tick is skipped (counted in `skippedTicks`) — the scheduler never queues
/// scans behind a slow one. The snapshot is collected on a detached task
/// (never on the caller's actor); the tracker update runs on the scheduler's
/// actor and the outcome is handed to `onResult`, which the app hops to the
/// main actor with.
///
/// `reset()` starts a fresh measuring window (wake from sleep): the tracker
/// is reset and any in-flight scan's result is discarded, so samples collected
/// before the wake can never flag anything.
public actor ScanScheduler {
    private let collect: @Sendable () throws -> [ProcessSnapshot]
    private let tracker: WindowTracker
    private var inFlight = false
    private var generation = 0

    /// Ticks that arrived while a scan was running and were skipped.
    public private(set) var skippedTicks = 0
    /// Scans whose result was delivered (discarded scans do not count).
    public private(set) var completedScans = 0
    /// True while a scan is running.
    public var isScanInFlight: Bool { inFlight }

    /// - Parameters:
    ///   - collect: the blocking snapshot collection (e.g. `ps`). Runs on a
    ///     detached task, off the main actor.
    ///   - tracker: the window tracker; updated only on this actor, using its
    ///     own clock for real elapsed time.
    public init(collect: @escaping @Sendable () throws -> [ProcessSnapshot],
                tracker: WindowTracker) {
        self.collect = collect
        self.tracker = tracker
    }

    /// One timer tick. Returns immediately; the outcome (or failure) is
    /// delivered asynchronously when the scan finishes. A tick that arrives
    /// while a scan is in flight is skipped.
    public func tick(onResult: @escaping @Sendable (ScanOutcome) -> Void,
                     onFailure: @escaping @Sendable (Error) -> Void) {
        if inFlight {
            skippedTicks += 1
            return
        }
        inFlight = true
        let generation = self.generation
        let collect = self.collect
        Task.detached { [weak self] in
            do {
                let snapshot = try collect()
                guard let self else { return }
                await self.finish(snapshot: snapshot, generation: generation, onResult: onResult)
            } catch {
                guard let self else { return }
                await self.fail(error, generation: generation, onFailure: onFailure)
            }
        }
    }

    /// Start a fresh measuring window (e.g. wake from sleep). An in-flight
    /// scan keeps running but its result is discarded: it was collected
    /// before the reset and must not count towards the new window.
    public func reset() {
        generation += 1
        tracker.reset()
    }

    private func finish(snapshot: [ProcessSnapshot], generation: Int,
                        onResult: @Sendable (ScanOutcome) -> Void) {
        inFlight = false
        guard generation == self.generation else { return }
        completedScans += 1
        let result = tracker.update(snapshot: snapshot)
        onResult(ScanOutcome(snapshot: snapshot, result: result, scannedAt: tracker.clock.now))
    }

    private func fail(_ error: Error, generation: Int,
                      onFailure: @Sendable (Error) -> Void) {
        inFlight = false
        guard generation == self.generation else { return }
        onFailure(error)
    }
}
