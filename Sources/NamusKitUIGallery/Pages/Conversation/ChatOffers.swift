import Foundation
import NamusKitUI

/// The offers a conversation holds, worked out from every step in it, in order, by the samples' rules, as an app's own
/// record works them out: each offer's latest amount, whose turn it is and how it ended. The side that didn't name the
/// latest amount may accept, counter or decline it; the side that did may withdraw it; accepted, declined and
/// withdrawn are final. A step out of turn, after the end, or of an offer never made, changes nothing.
///
/// The one owner of those rules: the conversation's rows read each card from it, and the conversation checks each
/// answer against it before it sends one. Pure value code.
struct ChatOffers {
    /// One offer, as its steps so far leave it.
    private struct Offer {
        /// The item that names its latest amount, made or countered.
        var latest: String
        /// That amount, in rupees.
        var amount: Decimal
        /// Whether the person using the app named it.
        var isFromYou: Bool
        /// The earlier items whose amounts a counter answered.
        var countered: Set<String> = []
        /// How it ended; nil while it waits for an answer.
        var ended: OfferSummary.State?
    }

    /// Each offer, by the identifier its steps carry.
    private var offers: [String: Offer] = [:]

    /// The offers `messages` hold, their steps taken oldest first.
    init(_ messages: [SampleMessage]) {
        for message in messages {
            guard case .offer(let step) = message.content,
                  let offer = applying(step, from: message.id, byYou: message.isMine) else { continue }
            offers[step.offer] = offer
        }
    }

    /// The card `message` shows, where it makes or counters an offer: its amount, whose it is, and where the offer
    /// stands: open while it's the latest and nothing ended it, countered once a later amount answered it, or how the
    /// offer ended. Nil for an answer, which shows as its text, for a step that changed nothing, and for anything else.
    func summary(of message: SampleMessage) -> OfferSummary? {
        guard case .offer(let step) = message.content, step.step == .make || step.step == .counter,
              let amount = step.amount, let offer = offers[step.offer] else { return nil }
        let state: OfferSummary.State
        if offer.countered.contains(message.id) {
            state = .countered
        } else if offer.latest == message.id {
            state = offer.ended ?? .open
        } else {
            return nil
        }
        return OfferSummary(
            id: step.offer,
            step: step.step,
            price: SampleShop.rupees(amount),
            state: state,
            isFromYou: message.isMine
        )
    }

    /// The step the person using the app sends where they answer the card of `message` with `answer`: accepting its
    /// amount, declining or withdrawing it; for Counter, a counter of its amount, which the amount they enter takes the
    /// place of. Nil where `message` holds no open card, or the answer isn't theirs to give.
    func step(answering message: SampleMessage, with answer: OfferSummary.Step) -> SampleOfferStep? {
        guard let offer = summary(of: message), offer.state == .open else { return nil }
        let amount = answer == .accept || answer == .counter ? offer.price.amount : nil
        let step = SampleOfferStep(offer: offer.id, answer, amount: amount)
        return accepts(step, byYou: true) ? step : nil
    }

    /// Whether `step`, from the person using the app where `byYou`, would change its offer now: it's their turn, the
    /// offer is open, and it names the amount it must.
    func accepts(_ step: SampleOfferStep, byYou: Bool) -> Bool {
        applying(step, from: "", byYou: byYou) != nil
    }

    /// The offer `step` leaves, taken from the item `id`, by the person using the app where `byYou`; nil where it
    /// changes nothing.
    private func applying(_ step: SampleOfferStep, from id: String, byYou: Bool) -> Offer? {
        guard step.step != .make else {
            guard offers[step.offer] == nil, let amount = step.amount, amount > 0 else { return nil }
            return Offer(latest: id, amount: amount, isFromYou: byYou)
        }
        guard let offer = offers[step.offer], offer.ended == nil else { return nil }
        // Withdrawing is the latest amount's side's; every other answer is the other side's.
        let isTheirs = step.step == .withdraw ? offer.isFromYou == byYou : offer.isFromYou != byYou
        return isTheirs ? answering(offer, with: step, from: id, byYou: byYou) : nil
    }

    /// `offer`, open, once `step` answers it from the item `id`, by the side whose turn it is; nil where the step
    /// names the wrong amount.
    private func answering(_ offer: Offer, with step: SampleOfferStep, from id: String, byYou: Bool) -> Offer? {
        var offer = offer
        switch step.step {
        case .counter:
            guard let amount = step.amount, amount > 0 else { return nil }
            offer.countered.insert(offer.latest)
            offer.latest = id
            offer.amount = amount
            offer.isFromYou = byYou
        case .accept:
            guard step.amount == offer.amount else { return nil }
            offer.ended = .accepted
        case .decline:
            offer.ended = .declined
        case .withdraw:
            offer.ended = .withdrawn
        case .make:
            return nil
        }
        return offer
    }
}
