import NamusKitCore

/// One log entry as a test expects it: its level and its message. What the component tests at every level, and the
/// gallery's, expect of what the kit's components write, with the words no entry may carry and the shape every entry's
/// message has.
package struct Written: Equatable, CustomStringConvertible {
    /// The entry's level.
    package let level: LogLevel
    /// The entry's message.
    package let message: String

    /// An entry written at `level` with `message`.
    package init(_ level: LogLevel, _ message: String) {
        self.level = level
        self.message = message
    }

    /// The level and message of `entry`.
    package init(_ entry: LogEntry) {
        self.init(entry.level, entry.message)
    }

    /// The level, then the message.
    package var description: String {
        "\(level) \(message)"
    }

    /// Words the components under test are given as their titles, messages, descriptions and symbols. No entry may
    /// carry them.
    package static let appText = "Kq3 Private Words"

    /// Whether `message` has the shape every entry has: an event's name, then fields whose values are the kit's own
    /// words, Booleans, counts or redacted identifiers, and an `error` field holding an error's summary, its type and
    /// case. Free text, such as a title, doesn't fit.
    package static func hasEntryShape(_ message: String) -> Bool {
        // Extended syntax: spaces are ignored, so `\x20` is the one space between fields.
        message.wholeMatch(of: #/
            [a-z][A-Za-z]*
            ( \x20 ( [a-z][A-Za-z]*=( [a-z][A-Za-z]* | [0-9]+ | <id:[0-9a-f]{6}> | <redacted> )
                  | error=[A-Z][A-Za-z]*\.[a-z][A-Za-z]* ) )*
            /#) != nil
    }
}
