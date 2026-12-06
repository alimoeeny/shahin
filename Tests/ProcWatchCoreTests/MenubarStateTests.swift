import XCTest
@testable import ProcWatchCore

final class MenubarStateTests: XCTestCase {
    private func makeTracked(identity: String, command: String) -> TrackedProcess {
        TrackedProcess(
            identity: identity, pid: 1, command: command,
            startedAt: "2026-12-05 10:00:00", rssKB: 100, cpuPercent: 99.0,
            cpuSamples: 180, cpuOver: 180, memorySamples: 180, memoryOver: 0,
            isMisbehaving: true
        )
    }

    func testNoMisbehavingMeansInactive() {
        XCTAssertFalse(MenubarState.isActive(misbehaving: [], whitelisted: []))
    }

    func testOneNonWhitelistedMeansActive() {
        let proc = makeTracked(identity: "a", command: "llama.cpp-server")

        XCTAssertTrue(MenubarState.isActive(misbehaving: [proc], whitelisted: []))
    }

    func testAllWhitelistedMeansInactive() {
        let proc = makeTracked(identity: "a", command: "llama.cpp-server")

        XCTAssertFalse(MenubarState.isActive(misbehaving: [proc], whitelisted: ["llama.cpp-server"]))
    }

    func testOneWhitelistedOneNotMeansActive() {
        let whitelisted = makeTracked(identity: "a", command: "Google Chrome")
        let other = makeTracked(identity: "b", command: "llama.cpp-server")

        XCTAssertTrue(MenubarState.isActive(misbehaving: [whitelisted, other], whitelisted: ["google chrome"]))
    }

    func testKeyNormalizationMakesWhitelistEffective() {
        // Key normalization must match a key pushed by the app (basename, lowercased).
        let proc = makeTracked(identity: "a", command: "/usr/local/bin/Some Process")

        XCTAssertFalse(MenubarState.isActive(misbehaving: [proc], whitelisted: ["some process"]))
    }
}
