import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

/// One step of an offer as a conversation shows it, and the message text each step is sent with.
struct OfferSummaryTests {
    static let india = Locale(identifier: "en_IN")
    static let rupees = Price(amount: 4_500, currencyCode: "INR")

    /// An open offer of ₹4,500 the other person made.
    static func offer(
        step: OfferSummary.Step = .make,
        state: OfferSummary.State = .open,
        isFromYou: Bool = false
    ) -> OfferSummary {
        OfferSummary(id: "offer-1", step: step, price: rupees, state: state, isFromYou: isFromYou)
    }

    // MARK: The step

    @Test("A step keeps what the app gives: its step, price, state, side, answers, expiry and subject line")
    func kept() {
        let expiry = Date(timeIntervalSinceReferenceDate: 820_000_000)
        let offer = OfferSummary(
            id: "offer-1",
            step: .counter,
            price: Self.rupees,
            state: .countered,
            isFromYou: true,
            responses: [.withdraw],
            expirationDate: expiry,
            subject: Text(verbatim: "Steel kettle")
        )
        #expect(offer.id == "offer-1")
        #expect(offer.step == .counter)
        #expect(offer.price == Self.rupees)
        #expect(offer.state == .countered)
        #expect(offer.isFromYou)
        #expect(offer.responses == [.withdraw])
        #expect(offer.expirationDate == expiry)
        #expect(offer.subject == Text(verbatim: "Steel kettle"))
    }

    @Test("Unless the app narrows them, every answer may be given, with no expiry and no subject line of its own")
    func defaults() {
        let offer = Self.offer()
        #expect(offer.responses == [.accept, .counter, .decline, .withdraw])
        #expect(offer.expirationDate == nil)
        #expect(offer.subject == nil)
    }

    /// A card is drawn again only when its value changes: a state or an answer that didn't count would leave the old
    /// buttons showing.
    @Test("Two steps that differ only in their state, their side or their answers are different steps")
    func everyPartCounts() {
        let open = Self.offer()
        #expect(Self.offer(state: .accepted) != open)
        #expect(Self.offer(isFromYou: true) != open)
        var narrowed = open
        narrowed.responses = [.accept, .decline]
        #expect(narrowed != open)
    }

    @Test("Its steps and states are the ones an offer between two people goes through")
    func cases() {
        #expect(OfferSummary.Step.allCases == [.make, .counter, .accept, .decline, .withdraw])
        #expect(OfferSummary.State.allCases == [.open, .countered, .accepted, .declined, .withdrawn, .expired])
    }
}
