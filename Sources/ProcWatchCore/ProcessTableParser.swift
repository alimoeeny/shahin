import Foundation

/// Parses the output of:
///   ps -A -o pid=,ppid=,pcpu=,rss=,lstart=,command=
/// e.g.:
///     1     0   0.7  28208 Mon Nov 30 11:24:50 2026     /sbin/launchd
///
/// Layout (whitespace-separated):
///   pid ppid pcpu rss lstart(5 tokens) command(rest of line)
/// The command may itself contain spaces, so everything after the 4 numeric
/// columns and the 5 lstart tokens is treated as the command. The lstart
/// field is never parsed into a date; it is only used as part of the
/// process identity.
public enum ProcessTableParser {
    public static func parse(_ output: String) -> [ProcessSnapshot] {
        var snapshots: [ProcessSnapshot] = []
        for rawLine in output.split(separator: "\n", omittingEmptySubsequences: true) {
            guard let snapshot = parseLine(String(rawLine)) else { continue }
            snapshots.append(snapshot)
        }
        return snapshots
    }

    private static func parseLine(_ line: String) -> ProcessSnapshot? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return nil }

        // Numeric columns: pid ppid pcpu rss
        let headParts = trimmed.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard headParts.count >= 4 else { return nil }
        guard let pid = Int(headParts[0]),
              let ppid = Int(headParts[1]),
              let cpu = Double(headParts[2]),
              let rss = Int(headParts[3]) else { return nil }

        // Everything remaining after the 4 numeric columns.
        let rest = String(headParts[4])
        let restTokens = rest.split(separator: " ", omittingEmptySubsequences: true).map(String.init)

        let lstart: String
        let command: String
        if restTokens.count >= 6 {
            // lstart = first 5 tokens of the remainder; command = the rest.
            lstart = restTokens.prefix(5).joined(separator: " ")
            command = restTokens.suffix(from: 5).joined(separator: " ")
        } else if restTokens.count >= 1 {
            // Fewer than 5 tokens for lstart: treat the whole remainder as command.
            lstart = ""
            command = restTokens.joined(separator: " ")
        } else {
            return nil
        }

        guard !command.isEmpty else { return nil }

        return ProcessSnapshot(pid: pid, ppid: ppid, cpuPercent: cpu, rssKB: rss, command: command, startedAt: lstart)
    }
}
