import NamusKitChatUI
import NamusKitMessaging
import NamusKitUI
import SwiftUI

extension ThreadSummary.LastItem {
    /// A row's last item from a message: its preview's kind and words on one line, who wrote it where the row names
    /// them, when it was sent, and, for the person's own message, how far it has got, with the marks the conversation
    /// screens show (NamusKitChatUI's `DeliveryStatus(_:)`).
    init(_ message: Message, preview: MessagePreview, author: Text?) {
        self.init(
            kind: preview.kind,
            excerpt: preview.excerpt.flatMap(Excerpt.oneLine).map { Text(verbatim: $0) },
            author: author,
            date: message.sentDate,
            status: DeliveryStatus(message)
        )
    }
}

/// Text as a row shows it: on one line, and short.
enum Excerpt {
    /// The most characters an excerpt keeps: more than a row ever shows, and few enough that a long message doesn't
    /// weigh on every row it's compared with.
    static let maximumLength = 160

    /// `text` on one line: each run of spaces and line breaks made one space, trimmed at both ends, and cut to
    /// ``maximumLength`` characters; nil when nothing is left.
    static func oneLine(_ text: String) -> String? {
        var line = ""
        var count = 0
        var isAfterSpace = false
        for character in text {
            if character.isWhitespace {
                isAfterSpace = count > 0
                continue
            }
            // A space is kept only before a character that fits after it.
            let needed = isAfterSpace ? 2 : 1
            guard count + needed <= maximumLength else { break }
            if isAfterSpace {
                line.append(" ")
                isAfterSpace = false
            }
            line.append(character)
            count += needed
        }
        return line.isEmpty ? nil : line
    }
}
