import XCTest
@testable import ProcWatchCore

final class ProcessContextTests: XCTestCase {
    func testTmuxPaneMatchesTheExactTerminal() {
        let panes = "/dev/ttys004 /Users/ali:0.0\n/dev/ttys003 /Users/ali/prj/Shahin:0.0\n"
        XCTAssertEqual(TmuxPane.match(terminal: "ttys004", in: panes), "/Users/ali:0.0")
        XCTAssertEqual(TmuxPane.match(terminal: "ttys003", in: panes), "/Users/ali/prj/Shahin:0.0")
        XCTAssertNil(TmuxPane.match(terminal: "ttys00", in: panes))
    }

    func testContextUsesMatchingIdentityAndImmediateFamily() throws {
        let snapshots = ProcessTableParser.parse("""
            10 1 0.0 100 ?? Mon Nov 30 11:24:50 2026 tmux
            20 10 100.0 100 ttys004 Mon Nov 30 11:25:13 2026 -zsh
            30 20 0.0 100 ttys004 Mon Nov 30 11:25:14 2026 make test
            40 30 0.0 100 ttys004 Mon Nov 30 11:25:15 2026 swift test
            """)
        let context = try XCTUnwrap(ProcessContext(identity: "20@Mon Nov 30 11:25:13 2026", snapshots: snapshots))
        XCTAssertEqual(context.terminal, "ttys004")
        XCTAssertEqual(context.parent?.command, "tmux")
        XCTAssertEqual(context.children.map(\.pid), [30])
        XCTAssertNil(ProcessContext(identity: "20@older", snapshots: snapshots))
    }
}
