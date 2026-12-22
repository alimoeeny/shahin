import Foundation

/// Whitelist matching by normalized executable basename.
///
/// Existing keys (in memory or loaded from settings) are compared unchanged.
/// Keys already equal to the new basename still match. Old argument-derived
/// keys are not migrated: the old key may not contain the executable at all.
/// Re-add affected entries; a new entry matches every invocation with that
/// executable basename, including different scripts run by the same interpreter.
public enum Whitelist {
    /// Uses the first token only, honoring quotes and backslash escapes.
    /// The executable basename is lowercased and its whitespace collapsed.
    /// A flattened `ps` command with unquoted spaces in the executable path
    /// cannot distinguish those spaces from argument separators.
    public static func key(for command: String) -> String {
        let executable = firstToken(in: command)
        let basename = (executable as NSString).lastPathComponent
        return basename.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func firstToken(in command: String) -> String {
        var input = command.drop(while: \.isWhitespace).makeIterator()
        var token = ""
        var quote: Character?

        while let character = input.next() {
            if character == "\\", quote != "'" {
                guard let next = input.next() else {
                    token.append(character)
                    break
                }
                // Inside double quotes, backslashes before ordinary characters are literal.
                if quote == "\"", next != "\"", next != "\\", next != "$", next != "`", next != "\n" {
                    token.append(character)
                }
                if next != "\n" { token.append(next) }
            } else if let activeQuote = quote {
                if character == activeQuote {
                    quote = nil
                } else {
                    token.append(character)
                }
            } else if character == "'" || character == "\"" {
                quote = character
            } else if character.isWhitespace {
                break
            } else {
                token.append(character)
            }
        }
        return token
    }
}
