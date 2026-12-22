import Foundation
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Signal primitives for the kill flow. All functions are side-effecting and
/// return whether the signal was delivered; they never throw.
public enum ProcessKiller {
    /// SIGTERM. Returns true when the signal was delivered (0/already-exited is not an error).
    public static func terminate(pid: Int) -> Bool {
        kill(pid_t(pid), SIGTERM) == 0
    }

    /// SIGKILL. Returns true when the signal was delivered.
    public static func forceKill(pid: Int) -> Bool {
        kill(pid_t(pid), SIGKILL) == 0
    }

    /// Probe: true iff the process can still be signaled (`kill(pid, 0)` — true
    /// even for EPERM, false only on ESRCH).
    public static func isAlive(pid: Int) -> Bool {
        let result = kill(pid_t(pid), 0)
        return result == 0 || errno == EPERM
    }
}