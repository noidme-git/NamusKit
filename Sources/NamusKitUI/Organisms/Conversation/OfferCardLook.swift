import SwiftUI

/// What an offer's card says over and under its amount, and the answers it offers: pure value code, which its view
/// draws.
enum OfferCardLook {
    /// An answer the card offers, as one of its buttons.
    enum Answer: Hashable, CaseIterable {
        /// Says yes to the other side's amount.
        case accept
        /// Answers it with another amount.
        case counter
        /// Says no to it.
        case decline
        /// Takes back the person's own amount while it waits for an answer.
        case withdraw

        /// The step the answer takes, which the card hands the app.
        var step: OfferSummary.Step {
            switch self {
            case .accept: .accept
            case .counter: .counter
            case .decline: .decline
            case .withdraw: .withdraw
            }
        }

        /// The answer's button: "Accept", "Counter", "Decline" or "Withdraw".
        var title: LocalizedStringResource {
            switch self {
            case .accept:
                KitWords.accept
            case .counter:
                LocalizedStringResource(
                    "Counter",
                    bundle: #bundle,
                    comment: """
                        The button that answers another person's offer of an amount in a conversation with another \
                        amount, which the person enters next. A verb.
                        """
                )
            case .decline:
                KitWords.decline
            case .withdraw:
                KitWords.withdraw
            }
        }
    }

    /// The answers the card offers on `offer`, in the card's order: on the other side's open step, Accept, Counter and
    /// Decline; on the person's own, Withdraw; on an offer that was countered or has ended, none. Only those the app's
    /// rules allow, in its ``OfferSummary/responses``, show.
    static func answers(for offer: OfferSummary) -> [Answer] {
        guard offer.state == .open else { return [] }
        let turn: [Answer] = offer.isFromYou ? [.withdraw] : [.accept, .counter, .decline]
        return turn.filter { offer.responses.contains($0.step) }
    }

    /// The words over the amount: the app's subject line where it gives one, else what the step is.
    static func caption(of offer: OfferSummary) -> Text {
        offer.subject ?? Text(caption(for: offer.step))
    }

    /// What a step is, over its amount: "Counteroffer" for a counter, "Offer" for any other.
    static func caption(for step: OfferSummary.Step) -> LocalizedStringResource {
        if step == .counter {
            return LocalizedStringResource(
                "Counteroffer",
                bundle: #bundle,
                comment: """
                    Small words over an amount in a conversation, when it answers another person's offer with another \
                    amount; and the title of the sheet where the person enters that amount. A noun.
                    """
            )
        }
        return LocalizedStringResource(
            "Offer",
            bundle: #bundle,
            comment: """
                Small words over an amount one person offers another in a conversation, such as for an item for sale; \
                and the title of the sheet where the person enters an amount to offer. A noun.
                """
        )
    }

    /// The line under the amount, where the offer stands: "Waiting for a reply" on the person's own open step, nothing
    /// on the other side's, whose answers show, then "Countered", "Accepted", "Declined", "Withdrawn" or "Expired".
    static func stateWords(of offer: OfferSummary) -> LocalizedStringResource? {
        switch offer.state {
        case .open: offer.isFromYou ? waiting : nil
        case .countered: countered
        case .accepted: accepted
        case .declined: declined
        case .withdrawn: withdrawn
        case .expired: expired
        }
    }

    /// "Waiting for a reply": under the person's own open offer.
    private static let waiting = LocalizedStringResource(
        "Waiting for a reply",
        bundle: #bundle,
        comment: """
            Under an amount the person offered another person in a conversation, while it waits for their answer.
            """
    )

    /// "Countered": under an offer a later step answered with another amount.
    private static let countered = LocalizedStringResource(
        "Countered",
        bundle: #bundle,
        comment: """
            Under an amount offered in a conversation, once a later step answered it with another amount, which shows \
            after it. An adjective about the offer.
            """
    )

    /// "Accepted": under an offer the other side said yes to. Keyed, so a language can make it agree with the offer.
    private static let accepted = LocalizedStringResource(
        "offer-state.accepted",
        defaultValue: "Accepted",
        bundle: #bundle,
        comment: """
            Under an amount offered in a conversation, once the other person said yes to it, which ends the offer. An \
            adjective about the offer, which other languages may make agree with it.
            """
    )

    /// "Declined": under an offer the other side said no to. Keyed, so a language can make it agree with the offer.
    private static let declined = LocalizedStringResource(
        "offer-state.declined",
        defaultValue: "Declined",
        bundle: #bundle,
        comment: """
            Under an amount offered in a conversation, once the other person said no to it, which ends the offer. An \
            adjective about the offer, which other languages may make agree with it. Neutral: never blames or shames.
            """
    )

    /// "Withdrawn": under an offer its maker took back before an answer.
    private static let withdrawn = LocalizedStringResource(
        "Withdrawn",
        bundle: #bundle,
        comment: """
            Under an amount offered in a conversation, once the person who offered it took it back before an answer, \
            which ends the offer. An adjective about the offer.
            """
    )

    /// "Expired": under an offer that ran out unanswered. Keyed, so a language can make it agree with the offer.
    private static let expired = LocalizedStringResource(
        "offer-state.expired",
        defaultValue: "Expired",
        bundle: #bundle,
        comment: """
            Under an amount offered in a conversation, once it ran out before anyone answered it, which ends the \
            offer. An adjective about the offer, which other languages may make agree with it.
            """
    )
}
