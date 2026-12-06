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
}
