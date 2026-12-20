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

    func testEmptyStringYieldsEmptyKey() {
        XCTAssertEqual(Whitelist.key(for: ""), "")
    }
}
