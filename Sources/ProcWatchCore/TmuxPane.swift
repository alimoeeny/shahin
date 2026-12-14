import Foundation

public enum TmuxPane {
    public static func lookup(terminal: String) -> String? {
        let files = FileManager.default
        // shortcut: GUI launches don't inherit the shell's PATH; support standard install locations and the default socket.
        let paths = ["/opt/homebrew/bin/tmux", "/usr/local/bin/tmux", "/opt/local/bin/tmux"]
        guard let executable = paths.first(where: { files.isExecutableFile(atPath: $0) }) else { return nil }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = ["-N", "-L", "default", "list-panes", "-a", "-F",
                             "#{pane_tty} #{session_name}:#{window_index}.#{pane_index}"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let output = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        return match(terminal: terminal, in: String(decoding: output, as: UTF8.self))
    }

    static func match(terminal: String, in output: String) -> String? {
        let device = "/dev/\(terminal)"
        for line in output.split(whereSeparator: \.isNewline) {
            let fields = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            if fields.count == 2, fields[0] == device, !fields[1].isEmpty {
                return String(fields[1])
            }
        }
        return nil
    }
}
