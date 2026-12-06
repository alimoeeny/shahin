import Foundation

/// Whitelist matching by normalized command name.
///
/// The same process may be invoked with different absolute paths and
/// different whitespace — the key is the lowercased basename with collapsed
/// whitespace. Tests confirm the exact rules.
public enum Whitelist {
    /// Normalized key for a command: lowercased, whitespace collapsed,
    /// basename only (full paths reduce to the executable name).
    public static func key(for command: String) -> String {
        let trimmed = command.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let basename = (trimmed as NSString).lastPathComponent
        let lower = basename.lowercased()
        return lower
            .split(whereSeparator: { $0 == " " || $0 == "\t" || $0 == "\n" })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
