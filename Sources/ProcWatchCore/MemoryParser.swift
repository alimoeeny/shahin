import Foundation

/// Parses memory sizes like `512`, `512KB`, `2G`, `1.5GB` into kilobytes,
/// matching the unit `ps` reports for RSS.
public enum MemoryParser {
    public static func parse(_ text: String) -> Int? {
        let trimmed = text.trimmingCharacters(in: .whitespaces).uppercased()
        guard !trimmed.isEmpty else { return nil }

        var index = trimmed.startIndex
        while index < trimmed.endIndex, (trimmed[index].isNumber || trimmed[index] == ".") { index = trimmed.index(after: index) }
        guard index > trimmed.startIndex else { return nil }

        let numberStr = String(trimmed[trimmed.startIndex..<index])
        guard let number = Double(numberStr), number > 0 else { return nil }

        let suffix = String(trimmed[index...]).trimmingCharacters(in: .whitespaces)
        switch suffix {
        case "":
            // Bare number: kilobytes, matching ps's RSS column.
            return Int(number)
        case "B":
            // Bytes; keep the kilobyte scale with integer truncation.
            return Int(number / 1024)
        case "K", "KB":
            return Int(number)
        case "M", "MB":
            return Int(number * 1024)
        case "G", "GB":
            return Int(number * 1024 * 1024)
        case "T", "TB":
            return Int(number * 1024 * 1024 * 1024)
        default:
            return nil
        }
    }
}
