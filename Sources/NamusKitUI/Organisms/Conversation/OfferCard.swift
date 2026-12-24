import NamusKitCore
import SwiftUI

/// An offer of an amount, as a conversation shows it: what the step is, the amount, where the offer stands, and the
/// answers the person may give now.
///
/// The app passes one step of the offer, as its own record has it (``OfferSummary``), and what each answer does. Over
/// the amount the card says "Offer", or "Counteroffer" for a counter, or the app's subject line where the conversation
/// is about more than one thing; under it, where the offer stands: "Waiting for a reply" on the person's own open
/// offer, then "Countered", "Accepted", "Declined", "Withdrawn" or "Expired" once a later step answered it or it ended.
/// On the other side's open offer it's the person's turn, and the card offers Accept, Counter and Decline; on their
/// own, Withdraw. It offers only those the app's rules allow, in ``OfferSummary/responses``, and none once the offer
/// was countered or has ended. Each answer runs `onRespond` with its step at once: the app sends it, and for Counter
/// asks for the amount first. The card speaks only the kit's words and the app's subject line, never the app's message
/// text. It has no surface of its own: it draws on the one it sits on, such as a ``Bubble``'s.
///
/// ```swift
/// OfferCard(item.offer) { step in
///     if step == .counter {
///         isCountering = true
///     } else {
///         Task { await conversation.respond(to: item.offer.id, with: step) }
///     }
/// }
/// ```
///
/// - States: the person's own open step or the other side's; countered; accepted, declined, withdrawn or expired.
/// - Interactions: a tap on an answer.
///
/// Its answers sit side by side under a line, and stack at the accessibility text sizes; every part wraps and grows
/// with Dynamic Type, and mirrors in right-to-left languages. VoiceOver reads the card as a group: its words as one
/// element, as they show, "Offer, 4,500 Indian rupees, Waiting for a reply", then each answer as its own button, which
/// in a ``Bubble`` stays a button of its own too.
///
/// It writes to the log under "ui.offer-card": at info each answer chosen, by its step; at debug the state it shows,
/// with whose step it is, as it appears and as that changes. Never the amount, the subject or the offer's identifier.
/// The space between its parts comes from ``OfferCardTokens``.
///
/// Don't use it to work out the offer: pass the state, the side and the answers the app's rules give.
///
/// - Made of: the caption and the state line in text roles, a ``PriceText``, a ``Separator`` and the answers in the
///   ``TextButtonStyle``.
/// - Used by: an app's offers in conversations about a thing for sale, a service or a booking.
public struct OfferCard: View {
    private let offer: OfferSummary
    private let onRespond: (OfferSummary.Step) -> Void

    /// Creates an offer's card.
    ///
    /// - Parameters:
    ///   - offer: The step of the offer to show.
    ///   - onRespond: What an answer does, given its step: accepting, countering, declining or withdrawing.
    public init(_ offer: OfferSummary, onRespond: @escaping (OfferSummary.Step) -> Void) {
        self.offer = offer
        self.onRespond = onRespond
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let spacing = OfferCardSpacing(theme.components.offerCard, in: theme).spacing
        let events = OfferCardEvents(log: log)
        let answers = OfferCardLook.answers(for: offer)
        VStack(alignment: .leading, spacing: spacing) {
            VStack(alignment: .leading, spacing: spacing) {
                OfferCardLook.caption(of: offer)
                    .textRole(.caption)
                    .fixedSize(horizontal: false, vertical: true)
                PriceText(offer.price, emphasis: .prominent, zero: .amount)
                if let state = OfferCardLook.stateWords(of: offer) {
                    Text(state)
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .viewAccessibility(OfferCardLook.accessibility(of: offer))
            if !answers.isEmpty {
                let layout = theme.sideBySideLayout(spacing: theme.spacing.small, stackedSpacing: theme.spacing.xxSmall)
                Separator()
                layout {
                    ForEach(answers, id: \.self) { answer in
                        Button {
                            OfferCardLook.respond(answer, events: events, onRespond: onRespond)
                        } label: {
                            Text(answer.title)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(TextButtonStyle())
                        .viewAccessibility(OfferCardLook.answerAccessibility(answer)) { (_: OfferCardLook.Answer) in
                            OfferCardLook.respond(answer, events: events, onRespond: onRespond)
                        }
                    }
                }
                // Room for the marks Tamil and Telugu draw under the line, at the card's last edge.
                .textMarkRoom(.vertical)
            }
        }
        .viewAccessibility(OfferCardLook.cardAccessibility)
        .holdsControls(!answers.isEmpty)
        .onChange(of: offer.state, initial: true) { _, state in
            events.shown(state, isFromYou: offer.isFromYou)
        }
    }
}

#Preview("Offer card") {
    let offer = { (step: OfferSummary.Step, state: OfferSummary.State, isFromYou: Bool) in
        OfferSummary(
            id: "kettle",
            step: step,
            price: Price(amount: 4_500, currencyCode: "INR"),
            state: state,
            isFromYou: isFromYou
        )
    }
    let respond: (OfferSummary.Step) -> Void = { _ in }
    ThemesPreview {
        VStack(alignment: .leading, spacing: 24) {
            OfferCard(offer(.make, .open, false), onRespond: respond)
            OfferCard(offer(.counter, .open, true), onRespond: respond)
            OfferCard(offer(.make, .accepted, false), onRespond: respond)
        }
        .frame(width: 300)
    }
}
