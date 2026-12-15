import SwiftUI

/// The kit's words that more than one of its views says: the names of shared actions ("Cancel", "Copy", "Delete",
/// "Dismiss", "Send", "Try Again", "Play", "Pause", "Clear all", "Remove Red", "Search"), shared things ("Voice
/// message"), shared states ("Unavailable", "Unlimited", "Couldn't play", "No results") and shared counts ("3 new",
/// "3 left", "You can choose up to 5").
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

    /// "Delete": the action that deletes something people saved or were sent, such as a recent search, a saved address
    /// or a notification.
    static var delete: LocalizedStringResource {
        LocalizedStringResource(
            "Delete",
            bundle: #bundle,
            comment: """
                The name of the action that deletes a recent search from the list under a search field; the menu \
                item and action on a saved address that removes it; and the swipe button and action that delete an \
                entry from a list of notifications.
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

    /// "Play": the name of a button that plays a voice message, a video or a piece of audio, and a name Voice Control
    /// answers to for a voice message's player.
    static var play: LocalizedStringResource {
        LocalizedStringResource(
            "Play",
            bundle: #bundle,
            comment: "The name of a button that plays a voice message, a video or a piece of audio."
        )
    }

    /// "Pause": the name of a button that pauses a voice message, a video or a piece of audio while it plays.
    static var pause: LocalizedStringResource {
        LocalizedStringResource(
            "Pause",
            bundle: #bundle,
            comment: "The name of a button that pauses a voice message, a video or a piece of audio while it plays."
        )
    }

    /// "Couldn't play": what VoiceOver announces when a voice message, a video or a piece of audio can't be played, and
    /// a voice message player's value after.
    static var couldNotPlay: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't play",
            bundle: #bundle,
            comment: """
                What VoiceOver announces when a voice message, a video or a piece of audio can't be played, and its \
                value for a voice message's player after.
                """
        )
    }

    /// "3 of 5": a part of a whole, each already written, such as how many are chosen of the most that may be.
    static func part(_ part: Text, of whole: Text) -> Text {
        Text(
            "\(part) of \(whole)",
            bundle: #bundle,
            comment: """
                A part of a whole, each already written as the language writes it: how many options are chosen of the \
                most that may be, beside a group of chips, a long list people search or a list of people, such as 3 \
                of 5; or VoiceOver's value for the slider under a video or a piece of audio, where it's playing of its \
                whole length, such as 12 seconds of 1 minute, 2 seconds.
                """
        )
    }

    /// "12 seconds of 1 minute, 2 seconds": ``part(_:of:)`` as a string, for words the kit puts together in `locale`,
    /// such as a format style's.
    static func part(_ part: String, of whole: String, in locale: Locale) -> String {
        var words = LocalizedStringResource(
            "\(part) of \(whole)",
            bundle: #bundle,
            comment: """
                A part of a whole, each already written as the language writes it: how many options are chosen of the \
                most that may be, beside a group of chips, a long list people search or a list of people, such as 3 \
                of 5; or VoiceOver's value for the slider under a video or a piece of audio, where it's playing of its \
                whole length, such as 12 seconds of 1 minute, 2 seconds.
                """
        )
        words.locale = locale
        return String(localized: words)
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

    /// "Clear all": the button that clears every choice, such as the filters applied to results or the options chosen
    /// in a long list people search.
    static var clearAll: LocalizedStringResource {
        LocalizedStringResource(
            "Clear all",
            bundle: #bundle,
            comment: """
                The button that clears every choice at once: after the filters applied to results, which removes \
                every one of them; or beside the title of a long list people search and choose from, such as \
                languages, which clears every option chosen.
                """
        )
    }

    /// "Remove Red": the name of an X button that takes one thing a person chose away again, then that thing's words,
    /// such as an applied filter's or a chosen person's name.
    static func remove(_ chosen: Text) -> Text {
        Text(
            "Remove \(chosen)",
            bundle: #bundle,
            comment: """
                The name of an X button that takes one thing a person chose away again, then that thing's words: \
                another name Voice Control answers to for the button on an applied filter, such as Remove Red; and \
                the name of the button on the face of a person chosen from a list of people, such as Remove Asha.
                """
        )
    }

    /// "Search": what a search field in a list people choose from shows until they type.
    static var search: LocalizedStringResource {
        LocalizedStringResource(
            "Search",
            bundle: #bundle,
            comment: """
                Shown in the search field above a long list people choose from, such as languages, countries or \
                contacts, until they type.
                """
        )
    }

    /// "No results": what a list people search says where nothing matches what was typed.
    static var nothingFound: LocalizedStringResource {
        LocalizedStringResource(
            "No results",
            bundle: #bundle,
            comment: """
                Shown under the search of a long list people choose from, such as languages, countries or contacts, \
                when nothing in it matches what they typed.
                """
        )
    }

    /// "You can choose up to 5": what VoiceOver announces when a tap past a limit on how many may be chosen is refused.
    static func choiceLimit(_ limit: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "You can choose up to \(limit)",
            bundle: #bundle,
            comment: """
                Announced when someone tries to choose more options than allowed, in a group of chips or a long list \
                people search, such as You can choose up to 5.
                """
        )
    }
}
