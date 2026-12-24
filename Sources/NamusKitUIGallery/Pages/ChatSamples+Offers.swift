import NamusKitUI
import SwiftUI

extension ChatSampleView {
    /// An offer of 11,000 Indian rupees on the road bike, the first step, at `state`, the person's own or the other
    /// side's.
    nonisolated static func offer(_ state: OfferSummary.State, isFromYou: Bool) -> OfferSummary {
        OfferSummary(
            id: "bike",
            step: .make,
            price: Price(amount: 11_000, currencyCode: "INR"),
            state: state,
            isFromYou: isFromYou
        )
    }
}

extension ChatSample {
    /// The offer this sample's card shows: the other side's open offer, the person's own, then each way an offer ends;
    /// nil for the samples of other components. The one place the gallery and the tests that read it take each offer
    /// card's offer from.
    var offer: OfferSummary? {
        switch self {
        case .offerCard: ChatSampleView.offer(.open, isFromYou: false)
        case .offerCardFromYou: ChatSampleView.offer(.open, isFromYou: true)
        case .offerCardCountered: ChatSampleView.offer(.countered, isFromYou: true)
        case .offerCardAccepted: ChatSampleView.offer(.accepted, isFromYou: false)
        case .offerCardDeclined: ChatSampleView.offer(.declined, isFromYou: true)
        case .offerCardWithdrawn: ChatSampleView.offer(.withdrawn, isFromYou: false)
        case .offerCardExpired: ChatSampleView.offer(.expired, isFromYou: true)
        default: nil
        }
    }
}

/// The other side's open offer, whose Counter opens the kit's sheet for another amount, the offer's amount in its
/// field, as an app answers an offer. Whether the sheet shows is held as an app's state holds it.
struct OfferEntrySample: View {
    @State private var isCountering = false

    var body: some View {
        let offer = ChatSampleView.offer(.open, isFromYou: false)
        OfferCard(offer) { step in
            isCountering = step == .counter
        }
        .offerEntry(
            isPresented: $isCountering,
            step: .counter,
            currencyCode: offer.price.currencyCode,
            suggested: offer.price.amount
        ) { _ in }
    }
}
