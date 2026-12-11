import SwiftUI

/// The kit's words that more than one component says, each owned here once so every component says it the same way,
/// in one entry of the kit's catalogue with one set of translations: "Send", "Try Again" and "3 new".
///
/// Pure value code: it writes nothing to the log.
enum KitWords {
    /// "Send": the name of a button or an action that sends a message, a recording or a file.
    static var send: LocalizedStringResource {
        LocalizedStringResource(
            "Send",
            bundle: #bundle,
            comment: "The name of a button or an action that sends a message, a recording or a file."
        )
    }

    /// "Try Again": the name of a button that tries again something that failed.
    static var tryAgain: LocalizedStringResource {
        LocalizedStringResource(
            "Try Again",
            bundle: #bundle,
            comment: """
                The name of a button that tries again something that failed: loading what a screen shows, playing a \
                voice message, or sending or downloading a file.
                """
        )
    }

    /// "3 new": how many items the person hasn't seen, in the form the language gives that number.
    static func newCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) new",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a ring of a person's updates or stories, or for the button that scrolls a \
                conversation back to its newest messages: how many of them are new, such as 3 new. The one form is \
                for a single item.
                """
        )
    }
}
