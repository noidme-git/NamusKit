import NamusKitCore
import SwiftUI

/// What an offer's card says over and under its amount, the answers it offers, what VoiceOver hears of it, and what an
/// answer does: pure value code, and the seam its answers go through.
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

    /// What VoiceOver hears of the whole card: a group, whose words are one element and whose answers are buttons of
    /// their own. The group has no label of its own, which VoiceOver would read before the words and so say them twice.
    static let cardAccessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the card's words: one element, read as they show, the caption, the amount with its
    /// currency in words, then where the offer stands, a pause between each: "Offer, 4,500 Indian rupees, Waiting for a
    /// reply"; on the other side's open offer, whose answers follow, "Counteroffer, 4,500 Indian rupees".
    static func accessibility(of offer: OfferSummary) -> ViewAccessibility {
        let caption = caption(of: offer)
        let state = stateWords(of: offer).map { Text($0) }
        let parts = [caption, PriceFormat.spokenAmount(offer.price), state].compactMap(\.self)
        return .reading(.given(SpokenList.joined(parts) ?? caption))
    }

    /// What VoiceOver hears of an answer's button: its words, as a button, its activation answering through the seam
    /// that writes it.
    static func answerAccessibility(_ answer: Answer) -> ViewAccessibility {
        ViewAccessibility(activation: ViewAccessibility.ActionValue(answer))
    }

    /// What an answer does: writes it, by its step, then runs the app's `onRespond` with that step.
    static func respond(_ answer: Answer, events: OfferCardEvents, onRespond: (OfferSummary.Step) -> Void) {
        events.answered(answer.step)
        onRespond(answer.step)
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
                    amount; and the name of the field, at the top of the sheet, where the person enters that amount. A \
                    noun.
                    """
            )
        }
        return LocalizedStringResource(
            "Offer",
            bundle: #bundle,
            comment: """
                Small words over an amount one person offers another in a conversation, such as for an item for sale; \
                and the name of the field, at the top of the sheet, where the person enters an amount to offer. A noun.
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

/// What an offer's card writes to the log, under "ui.offer-card": each answer chosen, by its step, and each state the
/// card shows, with whose step it is. Never the amount, the subject or the offer's identifier.
struct OfferCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.offer-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the answer that takes `step`.
    func answered(_ step: OfferSummary.Step) {
        log.info("answered step=\(name: step)")
    }

    /// The card shows the offer at `state`, as it appears and as that changes, on the person's own step or the other
    /// side's.
    func shown(_ state: OfferSummary.State, isFromYou: Bool) {
        log.debug("shown state=\(name: state) isFromYou=\(isFromYou)")
    }
}

/// The space between an offer card's parts where it's drawn: the offer card tokens over the theme's, at the density
/// there.
struct OfferCardSpacing: Hashable {
    /// The space between the caption, the amount, the state line and the answers.
    let spacing: CGFloat

    /// The spacing of a card with `tokens` in `theme`.
    init(_ tokens: OfferCardTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
