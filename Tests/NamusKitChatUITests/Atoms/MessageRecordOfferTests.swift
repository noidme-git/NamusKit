import Foundation
import NamusKitChatUI
import NamusKitUI
import Testing

/// One step of an offer, as the chat screens read it, keeps the rules a step keeps on the wire: making, countering and
/// accepting name an amount above zero, declining and withdrawing name none, the currency is three capital letters,
/// and only a step that leaves the offer open says when it lapses. A message carries it beside its words, which are
/// the step's fallback.
struct MessageRecordOfferTests {
    let offerID = MessageRecord.Offer.ID(rawValue: "offer-1")!

    @Test("A step keeps what it was made with")
    func keepsItsParts() throws {
        let subject = try #require(ConversationRecord.Subject(rawValue: "item-9"))
        let step = try #require(MessageRecord.Offer(
            id: offerID,
            step: .make,
            amount: 4_500,
            currencyCode: "INR",
            subject: subject,
            expirationDate: at(3_600)
        ))
        #expect(step.id == offerID)
        #expect(step.step == .make)
        #expect(step.amount == 4_500)
        #expect(step.currencyCode == "INR")
        #expect(step.subject == subject)
        #expect(step.expirationDate == at(3_600))
    }

    @Test(
        "Making, countering and accepting name an amount above zero",
        arguments: [OfferSummary.Step.make, .counter, .accept]
    )
    func amountSteps(step: OfferSummary.Step) {
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: 1, currencyCode: "INR") != nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: Decimal(1) / 100, currencyCode: "INR") != nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: nil, currencyCode: "INR") == nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: 0, currencyCode: "INR") == nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: -5, currencyCode: "INR") == nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: .nan, currencyCode: "INR") == nil)
    }

    @Test("Declining and withdrawing name no amount", arguments: [OfferSummary.Step.decline, .withdraw])
    func answerSteps(step: OfferSummary.Step) {
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: nil, currencyCode: "INR") != nil)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: 5, currencyCode: "INR") == nil)
    }

    @Test("The currency is three capital letters, A to Z", arguments: [
        ("INR", true), ("EUR", true), ("inr", false), ("IN", false), ("INRS", false), ("", false), ("IÑR", false),
        ("I1R", false)
    ])
    func currencyCodes(code: String, isAdmitted: Bool) {
        #expect((MessageRecord.Offer(id: offerID, step: .make, amount: 5, currencyCode: code) != nil) == isAdmitted)
    }

    @Test(
        "Only a step that leaves the offer open, making or countering, says when it lapses",
        arguments: [
            (OfferSummary.Step.make, Decimal?.some(5), true),
            (.counter, 5, true),
            (.accept, 5, false),
            (.decline, nil, false),
            (.withdraw, nil, false)
        ]
    )
    func expiry(step: OfferSummary.Step, amount: Decimal?, mayLapse: Bool) {
        let lapsing = MessageRecord.Offer(
            id: offerID,
            step: step,
            amount: amount,
            currencyCode: "INR",
            expirationDate: at(60)
        )
        #expect((lapsing != nil) == mayLapse)
        #expect(MessageRecord.Offer(id: offerID, step: step, amount: amount, currencyCode: "INR") != nil)
    }

    @Test("An offer's identifier travels with every step: 1 to 128 bytes of UTF-8, and a new one is random")
    func identifiers() {
        #expect(MessageRecord.Offer.ID(rawValue: "") == nil)
        #expect(MessageRecord.Offer.ID(rawValue: String(repeating: "a", count: 128)) != nil)
        #expect(MessageRecord.Offer.ID(rawValue: String(repeating: "a", count: 129)) == nil)
        #expect(MessageRecord.Offer.ID() != MessageRecord.Offer.ID())
        #expect(offerID.description == "offer-1")
    }

    @Test("A message carries a step beside its words, which are the step's fallback, and isn't empty with one")
    func bodyCarriesTheStep() throws {
        let step = try #require(MessageRecord.Offer(id: offerID, step: .decline, amount: nil, currencyCode: "INR"))
        let body = MessageRecord.Body(text: "Declined the offer", offer: step)
        #expect(body.offer == step)
        #expect(body.text == "Declined the offer")
        #expect(body.part == nil)
        #expect(!MessageRecord.Body(text: " ", offer: step).isEmpty)
        #expect(MessageRecord.Body(text: "Words").offer == nil)
    }
}
