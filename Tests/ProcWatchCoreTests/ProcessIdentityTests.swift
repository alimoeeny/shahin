import XCTest
@testable import ProcWatchCore

final class ProcessIdentityTests: XCTestCase {
    private func snap(_ pid: Int, _ start: String) -> ProcessSnapshot {
        ProcessSnapshot(pid: pid, ppid: 1, cpuPercent: 0, rssKB: 0, command: "x", startedAt: start, terminal: "??")
    }

    func testMatchesSamePidAndStart() {
        XCTAssertTrue(ProcessIdentity.matches(pid: 5, startedAt: "A", in: [snap(5, "A")]))
    }

    func testPidReusedWithDifferentStartDoesNotMatch() {
        XCTAssertFalse(ProcessIdentity.matches(pid: 5, startedAt: "A", in: [snap(5, "B")]))
    }

    func testMissingPidDoesNotMatch() {
        XCTAssertFalse(ProcessIdentity.matches(pid: 5, startedAt: "A", in: [snap(6, "A")]))
    }

    func testEmptyStartNeverMatches() {
        XCTAssertFalse(ProcessIdentity.matches(pid: 5, startedAt: "", in: [snap(5, "")]))
    }

    func testVerifyFailsClosedOnCollectError() {
        struct E: Error {}
        XCTAssertFalse(ProcessIdentity.verify(pid: 5, startedAt: "A") { throw E() })
    }

    func testVerifyUsesFreshSnapshots() {
        XCTAssertTrue(ProcessIdentity.verify(pid: 5, startedAt: "A") { [self.snap(5, "A")] })
        XCTAssertFalse(ProcessIdentity.verify(pid: 5, startedAt: "A") { [self.snap(5, "Z")] })
    }

    func testParseIdentity() {
        let p = ProcessIdentity.parse("42@Mon Nov 30 11:25:13 2026")
        XCTAssertEqual(p?.pid, 42)
        XCTAssertEqual(p?.startedAt, "Mon Nov 30 11:25:13 2026")
        XCTAssertNil(ProcessIdentity.parse("garbage"))
    }
}
