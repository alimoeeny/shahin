import XCTest
@testable import ProcWatchCore

final class ProcessTableParserTests: XCTestCase {

    func testParsesTypicalRows() {
        let output = """
            1     0   0.7  28208 ?? Mon Nov 30 11:24:50 2026     /sbin/launchd
          343     1   2.2  50928 ?? Mon Nov 30 11:25:13 2026     /usr/libexec/logd
        """
        let snapshots = ProcessTableParser.parse(output)
        XCTAssertEqual(snapshots.count, 2)
        XCTAssertEqual(snapshots[0].pid, 1)
        XCTAssertEqual(snapshots[0].ppid, 0)
        XCTAssertEqual(snapshots[0].cpuPercent, 0.7)
        XCTAssertEqual(snapshots[0].rssKB, 28208)
        XCTAssertEqual(snapshots[0].command, "/sbin/launchd")
        XCTAssertEqual(snapshots[0].startedAt, "Mon Nov 30 11:24:50 2026")
        XCTAssertEqual(snapshots[1].command, "/usr/libexec/logd")
    }

    func testCommandWithSpacesSurvives() {
        let output = "  346     1   0.0  7840 ?? Mon Nov 30 11:25:13 2026     /usr/libexec/UserEventAgent (System)"
        let snapshots = ProcessTableParser.parse(output)
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots[0].command, "/usr/libexec/UserEventAgent (System)")
    }

    func testCommandWithMultipleSpaces() {
        let output = "  999     1   12.5  1024 ?? Mon Nov 30 11:25:13 2026     /Applications/My App/helper --flag value"
        let snapshots = ProcessTableParser.parse(output)
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots[0].command, "/Applications/My App/helper --flag value")
    }

    func testIdentityKeyUsesPidAndStartTime() {
        let output = "  42     1   5.0  100 ?? Mon Nov 30 11:25:13 2026     /bin/someprocess"
        let snapshots = ProcessTableParser.parse(output)
        XCTAssertEqual(snapshots[0].identityKey, "42@Mon Nov 30 11:25:13 2026")
    }

    func testEmptyAndGarbageLinesAreSkipped() {
        let output = "\n\nthis is not a ps row\n\n  garbage\n"
        XCTAssertEqual(ProcessTableParser.parse(output), [])
    }

    func testMissingOrNonNumericNumericColumnsAreSkipped() {
        let output = "notanumber 1 5.0 100 ?? Mon Nov 30 11:25:13 2026     cmd"
        XCTAssertEqual(ProcessTableParser.parse(output), [])
    }

    func testStartTimeColumnWithLessThanFiveTokensFallsBackToCommand() {
        // Abnormal row: no clear lstart tokens; everything after the numeric
        // columns is treated as the command.
        let output = "  42     1   5.0  100 ??  /bin/someprocess"
        let snapshots = ProcessTableParser.parse(output)
        XCTAssertEqual(snapshots.count, 1)
        XCTAssertEqual(snapshots[0].command, "/bin/someprocess")
        XCTAssertEqual(snapshots[0].startedAt, "")
    }
}
