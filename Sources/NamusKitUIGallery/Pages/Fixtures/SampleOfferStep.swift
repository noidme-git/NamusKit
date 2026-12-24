import Foundation
import NamusKitUI

/// One step of an offer, as a made-up conversation sends it: the offer it's a step of, what it does, and the amount it
/// names, in rupees, where it names one. It goes with the kit's message text for the step, as any chat sends it, so a
/// list's row and a quote read what happened.
struct SampleOfferStep: Sendable, Equatable {
    /// The offer it's a step of: the identifier of the item that made it, the same on every step of one offer.
    let offer: String
    /// What it does to the offer.
    let step: OfferSummary.Step
    /// The amount it names, in rupees: the one offered or countered, or the one accepted; nil for declining and
    /// withdrawing, which name none.
    let amount: Decimal?

    /// The step `step` of the offer `offer`, naming `amount` where it names one.
    init(offer: String, _ step: OfferSummary.Step, amount: Decimal? = nil) {
        self.offer = offer
        self.step = step
        self.amount = amount
    }

    /// The message text it's sent with, as the samples' people write it: the kit's sentence for the step, "Offered
    /// ₹2,000" or "Declined the offer".
    var text: String {
        let price = amount.map(SampleShop.rupees)
        return OfferSummary.fallbackText(for: step, price: price, locale: SampleChats.writing) ?? ""
    }
}
