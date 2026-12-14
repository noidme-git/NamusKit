import Foundation

/// The kit's words that more than one of its views says: the names of shared actions ("Cancel", "Copy", "Delete",
/// "Dismiss", "Send", "Try Again"), shared things ("Voice message"), shared states ("Unavailable", "Unlimited") and
/// shared counts ("3 new", "3 left").
/// Each is declared here once, so the views that share a word share its one entry in the kit's catalogue, its one
/// comment to translators and its one set of translations, and extracting the strings never merges two comments into
/// one or rewrites the catalogue's.
///
/// A view names its button, its menu item, its accessibility action or its value with one of these, or with its own
/// word where no other view says it.
///
/// Pure value code: it writes nothing to the log.
enum KitWords {
    /// "Cancel": the action that leaves things as they were, such as the button in a question asked before an action
    /// that's hard to undo or before a link opens, or the action that throws away a recording.
    static var cancel: LocalizedStringResource {
        LocalizedStringResource(
            "Cancel",
            bundle: #bundle,
            comment: """
                The name of a button or an action that leaves things as they were: the button in a question asked \
                before an action that's hard to undo, such as sending an SOS, or before a link opens, which closes \
                the question; and VoiceOver's action on the Send button that throws away the voice message being \
                recorded.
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

    /// "Voice message": a recorded spoken clip, as Voice Control names its player, and as a quote of one or a list
    /// row names what it holds.
    static var voiceMessage: LocalizedStringResource {
        LocalizedStringResource(
            "Voice message",
            bundle: #bundle,
            comment: """
                A recorded spoken clip: a name Voice Control answers to for a voice message's player, and the word a \
                quote of one, or a list row, shows for what it holds.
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

    /// "3 left": how many of something limited are left, in the form the language gives that number; below zero reads
    /// as none.
    static func left(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) left",
            bundle: #bundle,
            comment: """
                How many of something limited are left, such as 3 left: VoiceOver's value for a button under a card \
                people swipe through, such as Highlight, that people can use a limited number of times; and the words \
                beside an allowance, such as likes or contacts a person may view. The one form is for a single one.
                """
        )
    }

    /// "Unlimited": an allowance with no limit, beside it or as a button's value.
    static var unlimited: LocalizedStringResource {
        LocalizedStringResource(
            "Unlimited",
            bundle: #bundle,
            comment: """
                An allowance with no limit, such as likes or contacts a person may view: shown beside the allowance, \
                and VoiceOver's value for a button under a card people swipe through, such as Boost, that people can \
                use as often as they like.
                """
        )
    }
}
