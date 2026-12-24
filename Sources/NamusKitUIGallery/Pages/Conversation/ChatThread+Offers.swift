import Foundation
import NamusKitUI

/// The conversation's offers, as ``ChatOffers`` works them out from its steps: the card each item shows, the one
/// being countered, and what each offer action leaves, which ``ChatThread/perform(_:at:)`` applies.
extension ChatThread {
    /// What one offer action leaves: the step it sends, as the person's newest item, and the item being countered
    /// after it.
    struct Negotiation: Equatable {
        /// The step it sends, which its offer takes from the person now; nil where it sends none.
        var step: SampleOfferStep?
        /// The item whose offer the person is countering after it; nil while they aren't.
        var countered: String?
    }

    /// The offers the conversation holds, as its steps so far leave them.
    var offers: ChatOffers {
        ChatOffers(messages)
    }

    /// The card of the offer `message` makes or counters, as the conversation's offers leave it; nil for an answer,
    /// which shows as its text, and for anything else.
    func offer(of message: SampleMessage) -> OfferSummary? {
        guard case .offer = message.content else { return nil }
        return offers.summary(of: message)
    }

    /// The offer the person is countering, as the sheet that asks for their amount shows it, with its amount in the
    /// field; nil while they aren't.
    var countering: OfferSummary? {
        counteredItem.flatMap { id in messages.first { $0.id == id } }.flatMap(offer(of:))
    }

    /// What `action` leaves: a new offer made, an offer answered from its card, or countered with the amount the
    /// sheet sends, or the countering stopped. Counter from a card asks for the amount first, and the sheet's closing
    /// without one sends nothing. A step its offer doesn't take from the person now is never sent; any other action
    /// leaves the offers as they are.
    func negotiation(_ action: ChatAction) -> Negotiation {
        let offers = offers
        var negotiation = Negotiation(countered: counteredItem)
        switch action {
        case .makeOffer(let amount):
            negotiation.step = SampleOfferStep(offer: nextSentID, .make, amount: amount)
        case .respond(let id, let answer):
            guard let message = messages.first(where: { $0.id == id }),
                  let step = offers.step(answering: message, with: answer) else { break }
            if answer == .counter {
                negotiation.countered = id
            } else {
                negotiation.step = step
            }
        case .counter(let amount):
            negotiation.step = countering.map { SampleOfferStep(offer: $0.id, .counter, amount: amount) }
            negotiation.countered = nil
        case .cancelCounter:
            negotiation.countered = nil
        default:
            break
        }
        if let step = negotiation.step, !offers.accepts(step, byYou: true) {
            negotiation.step = nil
        }
        return negotiation
    }
}
