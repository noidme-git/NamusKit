import Foundation

/// The kit's words that more than one of its views says: the names of shared actions ("Cancel", "Copy", "Delete",
/// "Dismiss", "Send", "Try Again") and shared states ("Unavailable", "3 new"). Each is declared here once, so the views that
/// share a word share its one entry in the kit's catalogue, its one comment to translators and its one set of
/// translations, and extracting the strings never merges two comments into one or rewrites the catalogue's.
///
/// A view names its button, its menu item, its accessibility action or its value with one of these, or with its own
/// word where no other view says it.
///
/// Pure value code: it writes nothing to the log.
enum KitWords {
    /// "Cancel": the action that stops something without doing it, such as a recording thrown away or a link left
    /// unopened.
    static var cancel: LocalizedStringResource {
        LocalizedStringResource(
            "Cancel",
            bundle: #bundle,
            comment: """
                VoiceOver's action on the Send button that throws away the voice message being recorded. Also the \
                button that closes a question asked before a link opens, leaving the link unopened.
                """
        )
    }

    /// "Copy": the action that copies what a view shows, such as what a QR code holds, or a coupon code or an ID.
    static var copy: LocalizedStringResource {
        LocalizedStringResource(
            "Copy",
            bundle: #bundle,
            comment: """
                The name of an accessibility action on a QR code, offered by VoiceOver and Voice Control: it copies \
                what the code holds, such as a link, so it can be pasted instead of scanned. Also the name of the \
                button beside a coupon code or an ID that copies it.
                """
        )
    }

    /// "Delete": the action that deletes something people saved, such as a recent search or a saved address.
    static var delete: LocalizedStringResource {
        LocalizedStringResource(
            "Delete",
            bundle: #bundle,
            comment: """
                The name of the action that deletes a recent search from the list under a search field; and the menu \
                item and action on a saved address that removes it.
                """
        )
    }

    /// "Dismiss": the action that takes something away, such as a banner's close button or a toast.
    static var dismiss: LocalizedStringResource {
        LocalizedStringResource(
            "Dismiss",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the X button that closes a banner. Also the action that \
                takes a short note at the edge of the screen away, offered in place of swiping it.
                """
        )
    }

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

    /// "Unavailable": something people can't buy or choose now, such as a price out of stock or a saved address the
    /// shop doesn't deliver to. A view writes it under what it marks, or gives it to VoiceOver to read after it, so the
    /// state shows by words as well as by a dimmed look.
    static var unavailable: LocalizedStringResource {
        LocalizedStringResource(
            "Unavailable",
            bundle: #bundle,
            comment: """
                Something people can't buy or choose now, such as a price out of stock or a saved address the shop \
                doesn't deliver to; written under it, or read by VoiceOver after it.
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
