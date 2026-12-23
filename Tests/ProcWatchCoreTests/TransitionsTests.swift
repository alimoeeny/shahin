import XCTest
@testable import ProcWatchCore

final class TransitionsTests: XCTestCase {
    func testDiffBaselineEmptySetsYieldEmptyPairs() {
        let (flagged, unflagged) = Transitions.diff(previous: [], current: [])
        XCTAssertTrue(flagged.isEmpty)
        XCTAssertTrue(unflagged.isEmpty)
    }

    func testDiffNewFlagForCurrentNotInPrevious() {
        let (flagged, unflagged) = Transitions.diff(previous: ["a"], current: ["a", "b"])
        XCTAssertEqual(flagged, ["b"])
        XCTAssertTrue(unflagged.isEmpty)
    }

    func testDiffUnflagForPreviousNotInCurrent() {
        let (flagged, unflagged) = Transitions.diff(previous: ["a", "b"], current: ["a"])
        XCTAssertTrue(flagged.isEmpty)
        XCTAssertEqual(unflagged, ["b"])
    }

    func testDiffIdenticalSetsYieldNoDifference() {
        let (flagged, unflagged) = Transitions.diff(previous: ["a", "b"], current: ["b", "a"])
        XCTAssertTrue(flagged.isEmpty)
        XCTAssertTrue(unflagged.isEmpty)
    }

    func testDiffFlagsAndUnflagsTogether() {
        let (flagged, unflagged) = Transitions.diff(
            previous: ["a", "b"],
            current: ["b", "c"]
        )
        XCTAssertEqual(flagged, ["c"])
        XCTAssertEqual(unflagged, ["a"])
    }

    // MARK: - Unflag command name (U17)

    private func snapshot(identity: String, command: String) -> ProcessSnapshot {
        // identity is "pid@startedAt"; split it back for the snapshot fields.
        let parts = identity.split(separator: "@", maxSplits: 1)
        return ProcessSnapshot(pid: Int(parts[0]) ?? 0, ppid: 1,
                               cpuPercent: 10, rssKB: 100, command: command,
                               startedAt: String(parts[1]))
    }

    private func retained(identity: String, command: String) -> StickyRetention.Entry {
        StickyRetention.Entry(identity: identity, pid: 1, command: command,
                              startedAt: "start", firstSeenAt: Date(), lastActiveAt: Date(),
                              isActive: false, rssKB: 100, cpuPercent: 10)
    }

    func testUnflagCommandPrefersCurrentSnapshot() {
        let identity = "4242@start-a"
        let command = Transitions.unflagCommand(
            for: identity,
            snapshot: [snapshot(identity: identity, command: "node server.js")],
            retained: [retained(identity: identity, command: "old name")],
            lastKnown: [identity: "older name"]
        )
        XCTAssertEqual(command, "node server.js")
    }

    func testUnflagCommandFallsBackToRetainedEntry() {
        let identity = "4242@start-a"
        let command = Transitions.unflagCommand(
            for: identity,
            snapshot: [],
            retained: [retained(identity: identity, command: "node server.js")],
            lastKnown: [identity: "older name"]
        )
        XCTAssertEqual(command, "node server.js")
    }

    func testUnflagCommandFallsBackToLastKnownWhenProcessExited() {
        let identity = "4242@start-a"
        let command = Transitions.unflagCommand(
            for: identity,
            snapshot: [],
            retained: [],
            lastKnown: [identity: "node server.js"]
        )
        XCTAssertEqual(command, "node server.js")
    }

    func testUnflagCommandNilWhenNeverSeen() {
        let command = Transitions.unflagCommand(
            for: "9999@start-z",
            snapshot: [],
            retained: [],
            lastKnown: [:]
        )
        XCTAssertNil(command)
    }
}
