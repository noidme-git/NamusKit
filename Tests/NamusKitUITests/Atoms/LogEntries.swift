import NamusKitCore
import Testing

/// What the component tests at every level expect of a log entry: its level and message, no words the app gave, and
/// the shape every entry's message has.
extension LogCoverageTests {
    /// Words the components under test are given as their titles, messages, descriptions and symbols. No entry may
    /// carry them.
    nonisolated static let appText = "Kq3 Private Words"

    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let message: String

        init(_ level: LogLevel, _ message: String) {
            self.level = level
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.message)
        }

        var description: String {
            "\(level) \(message)"
        }
    }

    /// Whether `message` has the shape every entry has: an event's name, then fields whose values are the kit's own
    /// words, Booleans, counts or redacted identifiers, and an `error` field holding an error's summary, its type and
    /// case. Free text, such as a title, doesn't fit.
    static func hasEntryShape(_ message: String) -> Bool {
        // Extended syntax: spaces are ignored, so `\x20` is the one space between fields.
        message.wholeMatch(of: #/
            [a-z][A-Za-z]*
            ( \x20 ( [a-z][A-Za-z]*=( [a-z][A-Za-z]* | [0-9]+ | <id:[0-9a-f]{6}> | <redacted> )
                  | error=[A-Z][A-Za-z]*\.[a-z][A-Za-z]* ) )*
            /#) != nil
    }

    @Test("An entry's shape takes an event's name and the kit's own fields, never free text", arguments: [
        ("cancelled thumb=upper", true), ("settled lowerBand=1 upperBand=3", true), ("shown id=<id:0a1b2c>", true),
        ("failed error=LoaderError.timedOut", true), ("drag cancelled", false), ("chosen title=Kq3 Private", false),
        ("Opened", false), ("settled band=", false)
    ])
    func entryShape(message: String, fits: Bool) {
        #expect(Self.hasEntryShape(message) == fits)
    }
}
