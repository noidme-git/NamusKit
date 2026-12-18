import SwiftUI

/// The kit's shared things, states and counts: "Voice message", "Couldn't play", "Unavailable", "Unlimited", "Unread",
/// "Pinned", "No results", "3 of 5", "3 chosen", "3 new", "3 left" and "You can choose up to 5". Each is declared here
/// once, as the shared actions are beside the type, so it keeps one entry in the kit's catalogue.
extension KitWords {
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

    /// "3 chosen": how many options are chosen, in the form the language gives that number: under the title of a long
    /// list people search, in a filter, and as VoiceOver's value for such a list, or a list of people, where any number
    /// may be chosen.
    static func chosen(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) chosen",
            bundle: #bundle,
            comment: """
                How many options are chosen, such as 3 chosen: under the title of a long list people search and \
                choose from, such as languages, in a filter or a preference, where tapping it opens the list; and \
                VoiceOver's value for such a list, or a list of people to choose, where any number may be chosen. The \
                one form is for a single option.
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

    /// "Unread": something the person hasn't opened yet, such as an entry in a list of what happened, or a
    /// conversation they marked unread.
    static var unread: LocalizedStringResource {
        LocalizedStringResource(
            "Unread",
            bundle: #bundle,
            comment: """
                VoiceOver's word for something the person hasn't opened yet: read first for an entry in a list of \
                what happened, such as a notification, and for the mark on a conversation's row the person marked \
                unread.
                """
        )
    }

    /// "Pinned": something kept where people find it first, such as a message pinned in its conversation or a
    /// conversation pinned to the top of a list.
    static var pinned: LocalizedStringResource {
        LocalizedStringResource(
            "Pinned",
            bundle: #bundle,
            comment: """
                VoiceOver's name for a pin: beside a message's time, the message is pinned in its conversation; on a \
                conversation's row, the person pinned the conversation to the top of their list.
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

    /// "+2": a count of the things there's no room to show, after those shown, such as a message's reactions or a
    /// product's colours.
    static func overflow(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "+\(count)",
            bundle: #bundle,
            comment: """
                A count of the things there's no room to show, after those shown, such as +2: the chip after a \
                message's reactions, and the count after the colours shown on a product's card.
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
