import XCTest
@testable import ProcWatchCore

final class WhitelistManagerTests: XCTestCase {
    // MARK: - Listing

    func testEntriesAreSortedAlphabetically() {
        let manager = WhitelistManager(keys: ["node", "caffeinate", "Google Chrome"])
        XCTAssertEqual(manager.entries, ["Google Chrome", "caffeinate", "node"])
    }

    func testCountAndContains() {
        let manager = WhitelistManager(keys: ["node", "python3"])
        XCTAssertEqual(manager.count, 2)
        XCTAssertTrue(manager.contains("node"))
        XCTAssertFalse(manager.contains("ruby"))
    }

    func testEmptyManagerListsNothing() {
        let manager = WhitelistManager()
        XCTAssertTrue(manager.entries.isEmpty)
        XCTAssertEqual(manager.count, 0)
    }

    // MARK: - Adding and removing

    func testAddThenRemove() {
        var manager = WhitelistManager()
        manager.add("node")
        XCTAssertTrue(manager.contains("node"))
        manager.remove("node")
        XCTAssertFalse(manager.contains("node"))
        XCTAssertTrue(manager.entries.isEmpty)
    }

    func testRemoveOnlyAffectsThatKey() {
        var manager = WhitelistManager(keys: ["node", "python3"])
        manager.remove("node")
        XCTAssertEqual(manager.entries, ["python3"])
    }

    func testRemoveAbsentKeyIsANoOp() {
        var manager = WhitelistManager(keys: ["node"])
        manager.remove("ruby")
        XCTAssertEqual(manager.entries, ["node"])
    }

    func testToggleFlipsMembershipAndReturnsState() {
        var manager = WhitelistManager()
        XCTAssertTrue(manager.toggle("node"))
        XCTAssertTrue(manager.contains("node"))
        XCTAssertFalse(manager.toggle("node"))
        XCTAssertFalse(manager.contains("node"))
    }

    // MARK: - Coverage labels (U5)

    func testAddLabelNamesTheKeyItCovers() {
        XCTAssertEqual(WhitelistManager.addLabel(for: "node"), "Whitelist all 'node'")
    }

    func testAddLabelQuotesMultiWordKey() {
        XCTAssertEqual(WhitelistManager.addLabel(for: "google chrome"), "Whitelist all 'google chrome'")
    }

    func testRemoveLabelNamesTheKey() {
        XCTAssertEqual(WhitelistManager.removeLabel(for: "node"), "Remove 'node' from whitelist")
    }

    // MARK: - Saving

    func testSettingsRoundTripPreservesWhitelist() {
        let manager = WhitelistManager(keys: ["node", "python3"])
        let restored = WhitelistManager(settings: manager.settings(stickyEnabled: false))
        XCTAssertEqual(restored, manager)
    }

    func testRemovalIsSavedAcrossRestart() {
        var manager = WhitelistManager(keys: ["node", "python3"])
        manager.remove("node")
        // Encode → decode is what a restart does.
        let data = manager.settings(stickyEnabled: true).encode()
        let restored = WhitelistManager(settings: PersistedSettings.decode(data))
        XCTAssertEqual(restored.entries, ["python3"])
        XCTAssertFalse(restored.contains("node"))
    }

    func testAdditionIsSavedAcrossRestart() {
        var manager = WhitelistManager()
        manager.add("caffeinate")
        let data = manager.settings(stickyEnabled: true).encode()
        let restored = WhitelistManager(settings: PersistedSettings.decode(data))
        XCTAssertEqual(restored.entries, ["caffeinate"])
    }

    func testSettingsCarryStickyFlag() {
        let manager = WhitelistManager(keys: ["node"])
        XCTAssertFalse(manager.settings(stickyEnabled: false).stickyEnabled)
        XCTAssertTrue(manager.settings(stickyEnabled: true).stickyEnabled)
    }

    // MARK: - Removing takes effect on the next scan

    func testRemovedEntryStopsMutingOnNextScan() {
        let proc = TrackedProcess(
            identity: "4242@start-a", pid: 4242, command: "node server.js",
            startedAt: "start-a", rssKB: 100, cpuPercent: 99.0,
            cpuSamples: 180, cpuOver: 180, memorySamples: 0, memoryOver: 0,
            isMisbehaving: true
        )
        var manager = WhitelistManager(keys: ["node"])
        // While whitelisted the next scan stays quiet.
        XCTAssertFalse(MenubarState.isActive(misbehaving: [proc], whitelisted: manager.keys))
        // Removing the entry means the very next scan flags it again.
        manager.remove("node")
        XCTAssertTrue(MenubarState.isActive(misbehaving: [proc], whitelisted: manager.keys))
    }
}