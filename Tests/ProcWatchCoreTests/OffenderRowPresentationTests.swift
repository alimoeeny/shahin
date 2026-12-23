import Foundation
import XCTest
@testable import ProcWatchCore

final class OffenderRowPresentationTests: XCTestCase {
    func testCPUOnlyEmphasizesCPUAndShowsMemoryInMB() {
        let row = presentation(reason: .cpu, rssKB: 192 * 1024)
        XCTAssertEqual(row.icons.map(\.symbolName), ["cpu"])
        XCTAssertEqual(row.icons.map(\.reasonLabel), ["High CPU"])
        XCTAssertEqual(row.measurements.map(\.text), ["98% CPU", "192 MB memory"])
        XCTAssertEqual(row.measurements.map(\.isFlagged), [true, false])
    }

    func testMemoryOnlyLeadsWithMemoryInGB() {
        let row = presentation(reason: .memory, rssKB: 6_501_171)
        XCTAssertEqual(row.icons.map(\.symbolName), ["memorychip"])
        XCTAssertEqual(row.icons.map(\.reasonLabel), ["High memory"])
        XCTAssertEqual(row.measurements.map(\.text), ["6.2 GB memory", "98% CPU"])
        XCTAssertEqual(row.measurements.map(\.isFlagged), [true, false])
    }

    func testBothReasonsEmphasizeBothMeasurements() {
        let row = presentation(reason: .cpuAndMemory, rssKB: 2 * 1024 * 1024)
        XCTAssertEqual(row.icons.map(\.symbolName), ["cpu", "memorychip"])
        XCTAssertEqual(row.measurements.map(\.text), ["98% CPU", "2 GB memory"])
        XCTAssertEqual(row.measurements.map(\.isFlagged), [true, true])
    }

    func testResolvedRowRetainsItsIconsAndLastMeasurements() {
        let active = presentation(reason: .memory, rssKB: 2 * 1024 * 1024)
        let resolved = presentation(reason: .memory, rssKB: 2 * 1024 * 1024, isActive: false)
        XCTAssertEqual(resolved, active)
    }

    func testMemoryUnitSwitchesAtOneGB() {
        let gb = 1024 * 1024
        XCTAssertTrue(presentation(reason: .memory, rssKB: gb - 1).measurements[0].text.hasSuffix(" MB memory"))
        XCTAssertEqual(presentation(reason: .memory, rssKB: gb).measurements[0].text, "1 GB memory")
    }

    func testNoReasonDoesNotInventAnOffender() {
        let row = presentation(reason: nil, rssKB: 4 * 1024 * 1024)
        XCTAssertTrue(row.icons.isEmpty)
        XCTAssertEqual(row.measurements.map(\.isFlagged), [false, false])
    }

    private func presentation(reason: FlagReason?, rssKB: Int, isActive: Bool = true) -> OffenderRowPresentation {
        OffenderRowPresentation(entry: StickyRetention.Entry(
            identity: "42", pid: 42, command: "example", startedAt: "start",
            firstSeenAt: .distantPast, lastActiveAt: .distantPast, isActive: isActive,
            rssKB: rssKB, cpuPercent: 98, flagReason: reason
        ))
    }
}
