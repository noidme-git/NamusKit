import SwiftUI

/// The kit's words that more than one of its views says: the names of shared actions ("Accept", "Decline",
/// "Cancel", "Close", "Copy", "Delete", "Dismiss", "Save", "Send", "Why am I seeing this ad?", "Try Again", "Play",
/// "Pause", "Like", "Mute", "Unmute", "Clear", "Clear all", "Remove", "Remove Red", "Search"), shared things ("Voice
/// message"), shared states ("Unavailable", "Unlimited", "Unread", "Pinned", "Couldn't play", "Couldn't load",
/// "Couldn't do that", "No results") and shared counts ("3 new", "3 left", "+2", "3 more people", "You can choose up
/// to 5").
/// Each is declared here once, so the views that share a word share its one entry in the kit's catalogue, its one
/// comment to translators and its one set of translations, and extracting the strings never merges two comments into
/// one or rewrites the catalogue's.
///
/// A view names its button, its menu item, its accessibility action or its value with one of these, or with its own
/// word where no other view says it.
///
/// Pure value code: it writes nothing to the log.
enum KitWords {
    /// "Accept": the action that says yes to what another person asked, such as a request to connect, or a call ringing
    /// here.
    static var accept: LocalizedStringResource {
        LocalizedStringResource(
            "Accept",
            bundle: #bundle,
            comment: """
                The name of a button and an action that say yes to what another person asked: a request they sent, \
                such as one to connect; and the word under the button that answers a call ringing.
                """
        )
    }

    /// "Decline": the action that says no to what another person asked, such as a request to connect, or a call ringing
    /// here. A neutral word.
    static var decline: LocalizedStringResource {
        LocalizedStringResource(
            "Decline",
            bundle: #bundle,
            comment: """
                The name of a button and an action that say no to what another person asked: a request they sent, \
                such as one to connect, and the button that confirms it; and the word under the button that turns \
                down a call ringing. A neutral word: never one that blames or shames.
                """
        )
    }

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

    /// "Close": the X button that closes something shown over the screen, such as a banner, a photo shown full screen,
    /// or the screen after a call.
    static var close: LocalizedStringResource {
        LocalizedStringResource(
            "Close",
            bundle: #bundle,
            comment: """
                The name of an X button that closes what it's on: spoken, on a banner or a product's photos shown \
                full screen; and the word under it on the screen after a call ended.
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

    /// "Delete": the action that deletes something people saved or were sent, such as a recent search, a saved address,
    /// a notification or a conversation.
    static var delete: LocalizedStringResource {
        LocalizedStringResource(
            "Delete",
            bundle: #bundle,
            comment: """
                The name of the action that deletes a recent search from the list under a search field; the menu \
                item and action on a saved address that removes it; the swipe button and action that delete an entry \
                from a list of notifications; and the swipe button, menu item and action that delete a conversation \
                from its row.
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
                voice message, sending a message, or sending or downloading a file.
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

    /// "Clear": the action that clears one thing, such as what's chosen in one filter, or the text in a search field.
    static var clear: LocalizedStringResource {
        LocalizedStringResource(
            "Clear",
            bundle: #bundle,
            comment: """
                The name of a button that clears one thing: beside a filter's title in a list of filters, it clears \
                what's chosen in that filter alone. Also another name Voice Control answers to for the X in a search \
                field, which empties it.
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

    /// "₹1,000 – ₹5,000": two values with the dash a range takes between them, `lower` first, as a range slider shows
    /// its values and a price label a range of prices.
    static func range(_ lower: Text, _ upper: Text) -> Text {
        Text(
            "\(lower) – \(upper)",
            bundle: #bundle,
            comment: """
                Two values with a dash between them, lower first: a range slider's values over its track, such as \
                ₹1,000 – ₹5,000; and a price label's range of prices before a size or colour is chosen, such as \
                ₹499 – ₹899.
                """
        )
    }

    /// "Mute", keyed as the kit's shared word: the action that silences something, such as a video's sound or a
    /// conversation's notifications. A call's microphone has its own word, keyed as the call controls', so the
    /// English alone is never a key of its own.
    static var mute: LocalizedStringResource {
        LocalizedStringResource(
            "kit-words.mute",
            defaultValue: "Mute",
            bundle: #bundle,
            comment: """
                The name of a button or an action that silences something: under a video or a piece of audio, it \
                turns the sound off; on a conversation's row, as a swipe button, a menu item and an action, it \
                silences the conversation's notifications.
                """
        )
    }

    /// "Unmute": the action that lets something silenced sound again, such as a video or a conversation.
    static var unmute: LocalizedStringResource {
        LocalizedStringResource(
            "Unmute",
            bundle: #bundle,
            comment: """
                The name of a button or an action that lets something silenced sound again: under a video or a piece \
                of audio, it turns the sound back on; on a muted conversation's row, as a swipe button, a menu item \
                and an action, it lets the conversation's notifications sound again.
                """
        )
    }

    /// "Why am I seeing this ad?": the action that explains why an advert shows, such as a sponsored mark's
    /// information button or a sponsored product card's menu item.
    static var whyThisAd: LocalizedStringResource {
        LocalizedStringResource(
            "Why am I seeing this ad?",
            bundle: #bundle,
            comment: """
                The spoken name of the information button beside a Sponsored label, and the name of the menu item \
                and VoiceOver action on a sponsored product's card; each explains why the advert shows.
                """
        )
    }

    /// "Remove", keyed as a cart line's: the action that takes a line out of a cart or a saved list. The English alone
    /// is used in other senses elsewhere, such as taking a coupon off an order.
    static var removeLine: LocalizedStringResource {
        LocalizedStringResource(
            "cart-line.remove",
            defaultValue: "Remove",
            bundle: #bundle,
            comment: """
                The name of a button and an action that take a line out of a cart, or out of the list saved for \
                later: a quantity stepper's trash button at the lowest quantity, and a cart row's Remove button, \
                which VoiceOver also offers as an action.
                """
        )
    }

    /// "Save", keyed as the send button's: the action that keeps the changes to a message being edited. The English
    /// alone also names keeping a product among the person's saved ones, ``ProductCardLook/save``.
    static var save: LocalizedStringResource {
        LocalizedStringResource(
            "send-button.save",
            defaultValue: "Save",
            bundle: #bundle,
            comment: """
                The name of the button, and its VoiceOver action, that keeps the changes to a message being edited, \
                where the send button is while there's no edit.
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

    /// "Online": a person using the app now, under their name in a conversation and on their profile's card and tile,
    /// and VoiceOver's value for their picture with a green dot.
    static var online: LocalizedStringResource {
        LocalizedStringResource(
            "Online",
            bundle: #bundle,
            comment: """
                A person who is using the app now: the words under their name at the top of a conversation and on \
                their profile's card and tile, and VoiceOver's value for their picture with a green dot on it.
                """
        )
    }

    /// "Camera": a call's camera toggle, and the button beside a message being written that opens the camera.
    static var camera: LocalizedStringResource {
        LocalizedStringResource(
            "Camera",
            bundle: #bundle,
            comment: """
                The camera: the word under a call's toggle that turns the person's camera on and off, and \
                VoiceOver's name for it; and the name of the button beside a message being written that opens the \
                camera, to send a photo or a video.
                """
        )
    }

    /// "Flip": the button that switches between the front and back cameras, in a call and over a camera's preview.
    static var flip: LocalizedStringResource {
        LocalizedStringResource(
            "Flip",
            bundle: #bundle,
            comment: """
                The word under a call's button that switches between the front and back cameras, and VoiceOver's \
                name for it; and VoiceOver's name for the same button over a camera's preview, beside its shutter.
                """
        )
    }

    /// "Like": the action that likes something, such as a profile card in a deck, or a person's answer to a question
    /// on their profile.
    static var like: LocalizedStringResource {
        LocalizedStringResource(
            "Like",
            bundle: #bundle,
            comment: """
                The name of a button that likes something: under a profile or item card in a deck, the button that \
                likes it; and on a person's answer to a question on their profile, the heart that likes the answer, \
                which VoiceOver reads as a toggle.
                """
        )
    }
}
