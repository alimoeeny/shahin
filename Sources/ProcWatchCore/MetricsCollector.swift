import Foundation

/// Shells out to `ps` and parses its output into process snapshots.
///
/// `ps` is used rather than libproc for MVP simplicity and debuggability.
/// The interface is narrow so it can be swapped for libproc later without
/// touching the tracker/reporter. Immutable and thread-safe: the app calls
/// `collect()` from background tasks (scan loop and kill identity checks).
public final class MetricsCollector: Sendable {
    public enum CollectError: Error, CustomStringConvertible {
        case processFailed(String)
        case parseFailed(String)

        public var description: String {
            switch self {
            case .processFailed(let detail): return "ps failed: \(detail)"
            case .parseFailed(let detail): return "failed to parse ps output: \(detail)"
            }
        }
    }

    private let executable: String

    public init(executable: String = "/bin/ps") {
        self.executable = executable
    }

    /// Collect one snapshot of all processes.
    public func collect() throws -> [ProcessSnapshot] {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-Aww", "-o", "pid=,ppid=,pcpu=,rss=,tty=,lstart=,command="]

        let pipe = Pipe()
        process.standardOutput = pipe
        let errPipe = Pipe()
        process.standardError = errPipe

        do {
            try process.run()
        } catch {
            throw CollectError.processFailed(error.localizedDescription)
        }
        // Drain stdout before waitUntilExit(): ps blocks once the pipe buffer
        // is full, so waiting before reading would deadlock.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        guard process.terminationStatus == 0 else {
            let stderr = String(data: errPipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            throw CollectError.processFailed(stderr)
        }
        guard let text = String(data: data, encoding: .utf8) else {
            throw CollectError.parseFailed("non-UTF8 output")
        }
        return ProcessTableParser.parse(text)
    }
}
