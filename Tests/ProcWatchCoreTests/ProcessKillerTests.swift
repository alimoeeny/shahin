import XCTest
@testable import ProcWatchCore

/// Kill-flow primitives: SIGTERM, SIGKILL, alive probe, and dead-PID failure.
/// Processes are spawned via Foundation.Process (`/bin/sleep 30`) per the plan.
final class ProcessKillerTests: XCTestCase {
    /// Spawn `/bin/sleep <seconds>` and return its pid. Caller is responsible
    /// for the process lifetime; tests terminate it explicitly.
    private func spawnSleep(seconds: Int = 30) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["\(seconds)"]
        do {
            try process.run()
        } catch {
            XCTFail("failed to spawn /bin/sleep: \(error)")
        }
        return process.processIdentifier
    }

    /// Poll `kill(pid, 0)` until the process exits or the deadline passes.
    private func waitUntilExited(_ pid: Int32, timeout: TimeInterval = 5.0) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if !ProcessKiller.isAlive(pid: Int(pid)) { return true }
            usleep(50_000)
        }
        return false
    }

    private func snapshot(_ pid: Int32) -> ProcessSnapshot {
        ProcessSnapshot(pid: Int(pid), ppid: 1, cpuPercent: 0, rssKB: 0,
                        command: "sleep", startedAt: "expected-start")
    }

    private func send(_ signal: ProcessKiller.Signal, _ pid: Int32) -> Result<Void, ProcessKiller.Failure> {
        ProcessKiller.send(signal, pid: Int(pid), startedAt: "expected-start") { [snapshot(pid)] }
    }

    private func assertFailure(_ result: Result<Void, ProcessKiller.Failure>, _ expected: ProcessKiller.Failure,
                               file: StaticString = #filePath, line: UInt = #line) {
        guard case .failure(let reason) = result else {
            return XCTFail("Expected \(expected), but the signal was delivered", file: file, line: line)
        }
        XCTAssertEqual(reason, expected, file: file, line: line)
    }

    func testSIGTERMKillsSpawnedProcess() {
        let pid = spawnSleep()
        XCTAssertNoThrow(try send(.terminate, pid).get())
        XCTAssertTrue(waitUntilExited(pid), "process should exit after SIGTERM within 5s")
    }

    func testForceKillKillsStubbornProcess() {
        // sleep does not ignore SIGTERM, so simulate the stubborn case by
        // force-killing directly; the point is SIGKILL delivery + death.
        let pid = spawnSleep()
        XCTAssertNoThrow(try send(.forceKill, pid).get())
        XCTAssertTrue(waitUntilExited(pid), "process should exit after SIGKILL within 5s")
    }

    func testIsAliveProbe() {
        let pid = spawnSleep()
        XCTAssertTrue(ProcessKiller.isAlive(pid: Int(pid)), "freshly spawned process should be alive")
        XCTAssertNoThrow(try send(.terminate, pid).get())
        XCTAssertTrue(waitUntilExited(pid))
        XCTAssertFalse(ProcessKiller.isAlive(pid: Int(pid)), "exited process should not be alive")
    }

    func testSignalReportsAlreadyExitedWhenProcessDisappearsAfterVerification() {
        let pid = spawnSleep(seconds: 1)
        XCTAssertTrue(waitUntilExited(pid), "sleep 1 should exit on its own")
        assertFailure(send(.terminate, pid), .alreadyExited)
        assertFailure(send(.forceKill, pid), .alreadyExited)
    }

    func testVerificationDistinguishesExitChangedIdentityAndCollectionFailure() {
        enum CollectionError: Error { case unavailable }

        // None of these fixtures verify the child, so it should stay alive.
        let pid = spawnSleep()
        defer { _ = send(.forceKill, pid) }
        assertFailure(ProcessKiller.send(.terminate, pid: Int(pid), startedAt: "expected-start") { [] },
                      .alreadyExited)
        assertFailure(ProcessKiller.send(.forceKill, pid: Int(pid), startedAt: "different-start") { [snapshot(pid)] },
                      .processChanged)
        assertFailure(ProcessKiller.send(.terminate, pid: Int(pid), startedAt: "expected-start") {
            throw CollectionError.unavailable
        }, .cannotVerify)
        XCTAssertTrue(ProcessKiller.isAlive(pid: Int(pid)))
    }

    func testSignalErrnoMapsToPlainWords() {
        XCTAssertEqual(ProcessKiller.Failure(code: EPERM).message, "not permitted")
        XCTAssertEqual(ProcessKiller.Failure(code: EACCES).message, "not permitted")
        XCTAssertEqual(ProcessKiller.Failure(code: ESRCH).message, "process already exited")
        XCTAssertEqual(ProcessKiller.Failure(code: EINVAL).message, "could not deliver the stop signal")
    }
}