import Foundation

/// The kit's words for answering what passes between two people: "Accept" and "Decline", said to what another person
/// asked, such as a request to connect or an offer of an amount, and "Withdraw", which takes back what the person sent
/// while it waits. Each is declared here once, so it keeps one entry in the kit's catalogue.
extension KitWords {
    /// "Accept": the action that says yes to what another person asked, such as a request to connect or an offer of an
    /// amount, or a call ringing here.
    static var accept: LocalizedStringResource {
        LocalizedStringResource(
            "Accept",
            bundle: #bundle,
            comment: """
                The name of a button and an action that say yes to what another person asked: a request they sent, \
                such as one to connect, or an offer of an amount they made in a conversation; and the word under the \
                button that answers a call ringing.
                """
        )
    }

    /// "Decline": the action that says no to what another person asked, such as a request to connect or an offer of an
    /// amount, or a call ringing here. A neutral word.
    static var decline: LocalizedStringResource {
        LocalizedStringResource(
            "Decline",
            bundle: #bundle,
            comment: """
                The name of a button and an action that say no to what another person asked: a request they sent, \
                such as one to connect, and the button that confirms it, or an offer of an amount they made in a \
                conversation; and the word under the button that turns down a call ringing. A neutral word: never one \
                that blames or shames.
                """
        )
    }

    /// "Withdraw": the action that takes back what the person sent, while it waits for an answer: a request, such as
    /// one to connect, or an offer of an amount.
    static var withdraw: LocalizedStringResource {
        LocalizedStringResource(
            "Withdraw",
            bundle: #bundle,
            comment: """
                The button and action that take back what the person sent, which still waits for an answer: a \
                request, such as one to connect, or an offer of an amount they made in a conversation.
                """
        )
    }
}
