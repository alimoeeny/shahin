import XCTest
@testable import ProcWatchCore

final class PersistedSettingsTests: XCTestCase {
    func testRoundTrip() {
        let s = PersistedSettings(whitelist: ["a", "b"], stickyEnabled: false)
        XCTAssertEqual(PersistedSettings.decode(s.encode()), s)
    }

    func testNilAndCorruptDataGiveDefaults() {
        XCTAssertEqual(PersistedSettings.decode(nil), PersistedSettings())
        XCTAssertEqual(PersistedSettings.decode(Data("nope".utf8)), PersistedSettings())
    }

    func testUnknownVersionGivesDefaults() {
        let d = Data(#"{"version":99,"whitelist":["a"],"stickyEnabled":false}"#.utf8)
        XCTAssertEqual(PersistedSettings.decode(d), PersistedSettings())
    }

    func testMissingFieldsFallBackIndividually() {
        let d = Data(#"{"version":1,"whitelist":["a"]}"#.utf8)
        let s = PersistedSettings.decode(d)
        XCTAssertEqual(s.whitelist, ["a"])
        XCTAssertTrue(s.stickyEnabled)
    }

    func testKeyIsVersioned() {
        XCTAssertTrue(PersistedSettings.defaultsKey.hasSuffix(".v\(PersistedSettings.currentVersion)"))
    }
}
