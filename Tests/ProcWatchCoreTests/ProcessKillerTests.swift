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

    func testSIGTERMKillsSpawnedProcess() {
        let pid = spawnSleep()
        XCTAssertTrue(ProcessKiller.terminate(pid: Int(pid)), "SIGTERM should be delivered to a live process")
        XCTAssertTrue(waitUntilExited(pid), "process should exit after SIGTERM within 5s")
    }

    func testForceKillKillsStubbornProcess() {
        // sleep does not ignore SIGTERM, so simulate the stubborn case by
        // force-killing directly; the point is SIGKILL delivery + death.
        let pid = spawnSleep()
        XCTAssertTrue(ProcessKiller.forceKill(pid: Int(pid)), "SIGKILL should be delivered to a live process")
        XCTAssertTrue(waitUntilExited(pid), "process should exit after SIGKILL within 5s")
    }

    func testIsAliveProbe() {
        let pid = spawnSleep()
        XCTAssertTrue(ProcessKiller.isAlive(pid: Int(pid)), "freshly spawned process should be alive")
        XCTAssertTrue(ProcessKiller.terminate(pid: Int(pid)))
        XCTAssertTrue(waitUntilExited(pid))
        XCTAssertFalse(ProcessKiller.isAlive(pid: Int(pid)), "exited process should not be alive")
    }

    func testKillFailedReturnsFalseForDeadPid() {
        let pid = spawnSleep(seconds: 1)
        XCTAssertTrue(waitUntilExited(pid, timeout: 5.0), "sleep 1 should exit on its own")
        XCTAssertFalse(ProcessKiller.terminate(pid: Int(pid)), "SIGTERM on a dead pid must report failure (ESRCH)")
        XCTAssertFalse(ProcessKiller.forceKill(pid: Int(pid)), "SIGKILL on a dead pid must report failure (ESRCH)")
    }
}