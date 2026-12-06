import XCTest
@testable import ProcWatchCore

final class EventLogTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_783_000_000)
    private let t1 = Date(timeIntervalSince1970: 1_783_000_001)
    private let t2 = Date(timeIntervalSince1970: 1_783_000_002)

    func testRecordPrependsNewestFirst() {
        var log = EventLog()

        log.record(.flag, identity: "a", detail: "llama.cpp-server", at: t0)
        log.record(.unflag, identity: "a", at: t1)

        XCTAssertEqual(log.entries.count, 2)
        XCTAssertEqual(log.entries[0].kind, .unflag)   // newest first
        XCTAssertEqual(log.entries[0].at, t1)
        XCTAssertEqual(log.entries[1].kind, .flag)
        XCTAssertEqual(log.entries[1].at, t0)
    }

    func testCapIs200DropsOldest() {
        var log = EventLog(maxEntries: 200)

        for i in 0..<205 {
            log.record(.flag, identity: "proc-\(i)", at: Date(timeIntervalSince1970: Double(i)))
        }

        XCTAssertEqual(log.entries.count, 200)
        XCTAssertEqual(log.entries[0].identity, "proc-204") // newest retained
        XCTAssertEqual(log.entries[199].identity, "proc-5")   // oldest retained is within cap
    }

    func testRecordWithExplicitTimestampIsStoredAsIs() {
        var log = EventLog()

        log.record(.acknowledged, identity: "a", at: t1)

        XCTAssertEqual(log.entries[0].at, t1)
        XCTAssertEqual(log.entries[0].kind, .acknowledged)
    }

    func testIdentityAndDetailMayBeOmitted() {
        var log = EventLog()

        log.record(.cleared)

        XCTAssertNil(log.entries[0].identity)
        XCTAssertNil(log.entries[0].detail)
        XCTAssertEqual(log.entries[0].kind, .cleared)
    }

    func testDefaultKindIsOptionalTimestamp() {
        var log = EventLog()

        let before = Date()
        log.record(.killDone)
        let after = Date()

        XCTAssertGreaterThanOrEqual(log.entries[0].at, before)
        XCTAssertLessThanOrEqual(log.entries[0].at, after)
    }

    func testEntryEqualityMatchesKindIdentityDetailAndTimestamp() {
        let a = EventLog.Entry(kind: .flag, identity: "x", detail: "y", at: t0)
        let b = EventLog.Entry(kind: .flag, identity: "x", detail: "y", at: t0)
        let c = EventLog.Entry(kind: .unflag, identity: "x", detail: "y", at: t0)

        XCTAssertEqual(a, b)
        XCTAssertNotEqual(a, c)
    }

    func testEntryIdentityRoundTrip() {
        // Identity stored for per-process events, nil for list-wide ones.
        var log = EventLog()

        log.record(.whitelistAdded, identity: "proc-9", at: t0)
        log.record(.cleared, at: t1)

        XCTAssertEqual(log.entries[0].identity, nil)
        XCTAssertEqual(log.entries[1].identity, "proc-9")
    }
}
