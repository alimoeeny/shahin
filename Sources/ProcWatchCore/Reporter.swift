import Foundation

/// Renders tracked processes either as a human-readable ANSI table or as JSON.
public enum Reporter {

    // MARK: - Plain ANSI table

    public static func renderTable(tracked: [TrackedProcess], misbehaving: [TrackedProcess]) -> String {
        var lines: [String] = []

        let misses = misbehaving.count
        lines.append("\u{001B}[1m\nprocwatch — \(misses) misbehaving \(misses == 1 ? "process" : "processes")\u{001B}[0m")

        if tracked.isEmpty {
            lines.append("  (no processes tracked yet)")
            return lines.joined(separator: "\n")
        }

        lines.append("\(cell("PID", width: 7)) \(cell("%CPU", width: 7)) \(cell("RSS", width: 10)) \(cell("OVER", width: 22)) COMMAND")
        lines.append(String(repeating: "-", count: 88))

        for p in tracked {
            let color = p.isMisbehaving ? "\u{001B}[1;31m" : "\u{001B}[33m"
            let reset = "\u{001B}[0m"
            lines.append(
                "\(color)\(cell(String(p.pid), width: 7))\(reset) " +
                "\(String(format: "%6.1f", p.cpuPercent)) " +
                "\(cell(formatRSS(p.rssKB), width: 10)) " +
                "\(cell(overCell(p), width: 22)) " +
                "\(truncate(p.command, width: 40))"
            )
        }

        lines.append("")
        lines.append("(snapshot taken at \(sessionFormatter(Date()))")
        return lines.joined(separator: "\n")
    }

    private static func overCell(_ process: TrackedProcess) -> String {
        var parts: [String] = []
        if let cpu = process.cpuFraction { parts.append("cpu \(formatFraction(cpu))") }
        if let memory = process.memoryFraction { parts.append("mem \(formatFraction(memory))") }
        return parts.isEmpty ? "—" : parts.joined(separator: "  ")
    }

    private static func formatFraction(_ fraction: Double) -> String {
        String(format: "%.0f%%", fraction * 100)
    }

    private static func formatRSS(_ kb: Int) -> String {
        let mb = Double(kb) / 1024.0
        if mb >= 1024.0 {
            return String(format: "%.1fGB", mb / 1024.0)
        }
        return String(format: "%.0fMB", mb)
    }

    private static func cell(_ text: String, width: Int) -> String {
        guard text.count < width else { return String(text.prefix(width)) }
        return text + String(repeating: " ", count: width - text.count)
    }

    private static func truncate(_ text: String, width: Int) -> String {
        guard text.count > width else { return text }
        return String(text.prefix(width - 1)) + "…"
    }

    private static func sessionFormatter(_ date: Date) -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "HH:mm:ss"
        return fmt.string(from: date)
    }

    // MARK: - JSON

    public static func renderJSON(misbehaving: [TrackedProcess], tracked: [TrackedProcess], config: WindowTracker.Config) -> String? {
        struct Payload: Codable {
            let timestamp: TimeInterval
            let config: ConfigJSON
            let misbehaving: [TrackedProcess]
            let tracked: [TrackedProcess]
        }
        struct ConfigJSON: Codable {
            let cpuThreshold: Double
            let memoryThresholdKB: Int?
            let windowSeconds: TimeInterval
            let fraction: Double
            let interval: TimeInterval
        }
        let payload = Payload(
            timestamp: Date().timeIntervalSince1970,
            config: ConfigJSON(
                cpuThreshold: config.cpuThreshold,
                memoryThresholdKB: config.memoryThresholdKB,
                windowSeconds: config.windowSeconds,
                fraction: config.fraction,
                interval: config.interval
            ),
            misbehaving: misbehaving,
            tracked: tracked
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(payload) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
