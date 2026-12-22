import SwiftUI

/// The kit's shared things, states and counts: "Voice message", "Couldn't play", "Couldn't load", "Unavailable",
/// "Unlimited", "Unread", "Pinned", "No results", "3 of 5", "3 chosen", "3 new", "3 left", "You can choose up to 5" and
/// "Valid till 31 Dec". Each is declared here once, as the shared actions are beside the type, so it keeps one entry in
/// the kit's catalogue.
extension KitWords {
    /// "Mixed": VoiceOver's value for a checkbox that stands for several values while some of them are on and some
    /// off, such as "Select all" over a list where only some are chosen.
    static var mixed: LocalizedStringResource {
        LocalizedStringResource(
            "Mixed",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a checkbox that stands for several values while some are on and some off, such \
                as Select all over a list where only some are chosen.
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

    /// "Couldn't load": what VoiceOver says of something that failed to load: after an image's label, and as a
    /// screen's next rows or cards fail to load.
    static var couldNotLoad: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't load",
            bundle: #bundle,
            comment: """
                What VoiceOver says of something that failed to load: after the label of an image that failed, and \
                announced when the next rows or cards of a list fail to load.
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

    /// "3 left": how many of something limited are left, in the form the language gives that number, such as how many
    /// more photos fit under the slot that adds them; below zero reads as none.
    static func left(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) left",
            bundle: #bundle,
            comment: """
                How many of something limited are left, such as 3 left: VoiceOver's value for a button under a card \
                people swipe through, such as Highlight, that people can use a limited number of times; the words \
                beside an allowance, such as likes or contacts a person may view; and, under the slot that adds \
                photos, how many more photos fit, such as 12 left. The one form is for a single one.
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

    /// "+2": a count of the things there's no room to show, after those shown, such as a message's reactions, a
    /// product's colours, the people in a call past the tiles its grid has room for, or the options chosen in a filter
    /// past the first its chip shows. A count over a picture is ``OverflowCover``'s, in its short form.
    static func overflow(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "+\(count)",
            bundle: #bundle,
            comment: """
                A count of the things there's no room to show, after those shown, such as +2: the chip after a \
                message's reactions, the count after the colours shown on a product's card, the tile after the \
                people a call's grid has room for, and the options chosen in a filter after the first its chip \
                shows, such as Red +1.
                """
        )
    }

    /// "2 more": a count of the things there's no room to show, as VoiceOver reads the chip after a message's
    /// reactions, the count over an album's last tile, or a filter's chip past its first option, and as an order's row
    /// writes it under the lines it shows.
    static func more(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) more",
            bundle: #bundle,
            comment: """
                A count of the things there's no room to show, such as 2 more: VoiceOver's reading of the chip after \
                a message's reactions, of the count over the last tile of an album of photos and videos, and of the \
                options chosen in a filter past the first its chip shows, such as Red, 1 more; and the words under \
                the first items of an order in a list of orders. The one form is for a single one.
                """
        )
    }

    /// "3 more people": how many people there are past those shown, in the form the language gives that number, such
    /// as past the faces in a row of overlapping faces, or past the tiles a call's grid has room for. Words of their
    /// own, not a count's "3 more", since the languages say people with a noun of their own.
    static func morePeople(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) more people",
            bundle: #bundle,
            comment: """
                VoiceOver's words for how many more people there are than those shown, such as 3 more people: after \
                the names of the people whose faces show in a row of overlapping faces, and for the tile after the \
                people a call's grid has room for. The one form is for a single person.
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

    /// "Couldn't do that. Try again.": what a view says, and VoiceOver hears, when the app couldn't do what the person
    /// chose, such as a request's action or blocking someone.
    static var couldNotDoThat: LocalizedStringResource {
        LocalizedStringResource(
            "Couldn't do that. Try again.",
            bundle: #bundle,
            comment: """
                Shown, and announced by VoiceOver, when the app couldn't do what the person chose, such as accepting \
                a request from its bar, which keeps its buttons to try again, saving a form of preferences, under its \
                Save button, or blocking someone from a profile's menu, in an alert.
                """
        )
    }

    /// "Valid till 31 Dec": the last day something can be used, as the app gives it, written in `style`: an offer on a
    /// purchase, or an allowance that ends without renewing.
    static func validTill(_ date: Date, style: Date.FormatStyle) -> LocalizedStringResource {
        LocalizedStringResource(
            "Valid till \(date, format: style)",
            bundle: #bundle,
            comment: """
                Under an offer on a purchase, such as a coupon or a bank card discount, or under an allowance that \
                ends without renewing, such as a package's boosts: the last day it can be used, such as Valid till \
                31 Dec. VoiceOver reads an allowance's day in full, Valid till Tuesday, 5 January 2027.
                """
        )
    }
}
