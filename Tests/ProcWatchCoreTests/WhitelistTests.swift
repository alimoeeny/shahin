import XCTest
@testable import ProcWatchCore

final class WhitelistTests: XCTestCase {
    func testKeyFromFullPathBasename() {
        XCTAssertEqual(Whitelist.key(for: "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"), "google chrome")
    }

    func testKeyFromShortName() {
        XCTAssertEqual(Whitelist.key(for: "llama.cpp-server"), "llama.cpp-server")
    }

    func testKeyCollapsesWhitespaceAndLowercases() {
        XCTAssertEqual(Whitelist.key(for: "  Some  Process  Name  "), "some process name")
    }

    func testKeyTrimsTrailingSlashesAndCollapsesNestedSeparators() {
        XCTAssertEqual(Whitelist.key(for: "/usr/local/bin/caffeinate/"), "caffeinate")
    }

    func testEmptyStringYieldsEmptyKey() {
        XCTAssertEqual(Whitelist.key(for: ""), "")
    }
}
