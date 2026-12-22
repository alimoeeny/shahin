import XCTest
@testable import ProcWatchCore

final class WhitelistTests: XCTestCase {
    func testKeyIgnoresPathArguments() {
        XCTAssertEqual(Whitelist.key(for: "/usr/bin/python3 /x/app.py"), "python3")
    }

    func testKeyIgnoresArgumentsAfterShortName() {
        XCTAssertEqual(Whitelist.key(for: "node server.js --port 3"), "node")
    }

    func testKeyFromQuotedExecutablePathWithSpaces() {
        XCTAssertEqual(
            Whitelist.key(for: #""/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --incognito"#),
            "google chrome"
        )
    }

    func testKeyFromEscapedExecutablePathWithSpaces() {
        XCTAssertEqual(Whitelist.key(for: #"/opt/My\ Tools/Task\ Runner /x/input"#), "task runner")
    }

    func testKeyFromAdjacentQuotedAndUnquotedExecutableSegments() {
        XCTAssertEqual(Whitelist.key(for: #"/opt/'My Tools'/task" runner" --flag"#), "task runner")
    }

    func testKeyIgnoresQuotedArgumentsContainingSpacesAndSlashes() {
        XCTAssertEqual(Whitelist.key(for: #"/usr/bin/python3 "/x/my app.py" 'two words'"#), "python3")
    }

    func testKeyFromShortName() {
        XCTAssertEqual(Whitelist.key(for: "llama.cpp-server"), "llama.cpp-server")
    }

    func testKeyCollapsesWhitespaceAndLowercases() {
        XCTAssertEqual(Whitelist.key(for: "  'Some  Process  Name'  "), "some process name")
    }

    func testKeyTrimsTrailingSlashesAndCollapsesNestedSeparators() {
        XCTAssertEqual(Whitelist.key(for: "/usr/local/bin/caffeinate/"), "caffeinate")
    }

    func testEmptyOrWhitespaceOnlyCommandYieldsEmptyKey() {
        XCTAssertEqual(Whitelist.key(for: ""), "")
        XCTAssertEqual(Whitelist.key(for: " \t\n"), "")
    }
}
