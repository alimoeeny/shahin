#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// Signal delivery for the confirmed kill flow, with a fresh identity check
/// immediately before either signal.
public enum ProcessKiller {
    public enum Signal: Sendable {
        case terminate, forceKill
    }

    public enum Failure: Error, Equatable, Sendable {
        case notPermitted, alreadyExited, processChanged, cannotVerify, notDelivered

        public var message: String {
            switch self {
            case .notPermitted: return "not permitted"
            case .alreadyExited: return "process already exited"
            case .processChanged: return ProcessIdentity.changedMessage
            case .cannotVerify: return "could not verify the process"
            case .notDelivered: return "could not deliver the stop signal"
            }
        }

        init(code: Int32) {
            switch code {
            case EPERM, EACCES: self = .notPermitted
            case ESRCH: self = .alreadyExited
            default: self = .notDelivered
            }
        }
    }

    public static func send(_ signal: Signal, pid: Int, startedAt: String,
                            collect: () throws -> [ProcessSnapshot]) -> Result<Void, Failure> {
        guard let target = pid_t(exactly: pid), target > 0, !startedAt.isEmpty,
              let snapshots = try? collect() else { return .failure(.cannotVerify) }
        guard snapshots.contains(where: { $0.pid == pid }) else { return .failure(.alreadyExited) }
        guard ProcessIdentity.matches(pid: pid, startedAt: startedAt, in: snapshots) else {
            return .failure(.processChanged)
        }
        if kill(target, signal == .terminate ? SIGTERM : SIGKILL) == 0 { return .success(()) }
        return .failure(Failure(code: errno))
    }

    /// Probe: true if the process exists, even if this app cannot signal it.
    public static func isAlive(pid: Int) -> Bool {
        guard let target = pid_t(exactly: pid), target > 0 else { return false }
        let result = kill(target, 0)
        return result == 0 || errno == EPERM
    }
}
