import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitUI
import Testing

// A step that names an amount, a make or a counter, gives its bubble an offer card: where its offer stands, from all
// the conversation's steps, whether the person took it, and the answers they may give now, by turn and by the app's
// policy. An answer, a step that changed nothing and a deleted step show as their words. The card comes from
// OfferProgress, a molecule, so these tests sit with the molecules.
extension MessageItemTests {
    /// The bubble of `message` among `messages`, at `seconds`, its answers narrowed by `policy`.
    func offerItem(
        _ message: MessageRecord,
        among messages: [MessageRecord],
        at seconds: TimeInterval = 100,
        policy: (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] = { $0.responses(for: $1) }
    ) -> MessageItem {
        let progress = OfferProgress(messages, in: .direct, at: at(seconds))
        return MessageItem(message, offer: progress.summary(of: message, for: you.id, policy: policy), people: people)
    }

    @Test("The other side's open make shows its amount, open, theirs, with Accept, Counter and Decline")
    func theirOpenMake() throws {
        let make = offerStep(.make, 4_500, by: asha, lapsingAt: 600)
        let card = try #require(offerItem(make, among: [make]).offer)
        #expect(card == OfferSummary(
            id: "zebra-offer-1",
            step: .make,
            price: Price(amount: 4_500, currencyCode: "INR"),
            state: .open,
            isFromYou: false,
            responses: [.accept, .counter, .decline],
            expirationDate: at(600)
        ))
    }

    @Test("The person's own open counter offers Withdraw, and the amount it answered shows as countered")
    func ownCounter() throws {
        let make = offerStep(.make, 500, by: asha, at: 0)
        let counter = offerStep(.counter, 450, by: you, at: 10)
        let messages = [make, counter]
        let counterCard = try #require(offerItem(counter, among: messages).offer)
        #expect(counterCard.step == .counter)
        #expect(counterCard.state == .open)
        #expect(counterCard.isFromYou)
        #expect(counterCard.price == Price(amount: 450, currencyCode: "INR"))
        #expect(counterCard.responses == [.withdraw])
        let makeCard = try #require(offerItem(make, among: messages).offer)
        #expect(makeCard.state == .countered)
        #expect(makeCard.responses.isEmpty)
    }

    @Test(
        "Once an offer ends, its latest amount shows how, with no answers",
        arguments: [
            (OfferSummary.Step.accept, Decimal?.some(500), OfferSummary.State.accepted),
            (.decline, nil, .declined)
        ]
    )
    func ended(step: OfferSummary.Step, amount: Decimal?, state: OfferSummary.State) throws {
        let make = offerStep(.make, 500, by: asha, at: 0)
        let messages = [make, offerStep(step, amount, by: you, at: 10)]
        let card = try #require(offerItem(make, among: messages).offer)
        #expect(card.state == state)
        #expect(card.responses.isEmpty)
    }

    @Test("A withdrawn offer and a lapsed one say so")
    func withdrawnAndLapsed() throws {
        let make = offerStep(.make, 500, by: you, lapsingAt: 60, at: 0)
        #expect(offerItem(make, among: [make, offerStep(.withdraw, by: you, at: 10)]).offer?.state == .withdrawn)
        #expect(offerItem(make, among: [make], at: 59).offer?.state == .open)
        let lapsed = try #require(offerItem(make, among: [make], at: 60).offer)
        #expect(lapsed.state == .expired)
        #expect(lapsed.responses.isEmpty)
    }

    @Test("An answer, a step that changed nothing and a deleted step show as their words, with no card")
    func wordsOnly() {
        let make = offerStep(.make, 500, by: asha, at: 0)
        let accept = offerStep(.accept, 500, by: you, at: 10)
        let stray = offerStep(.counter, 400, by: asha, offer: secondOffer, at: 20)
        let messages = [make, accept, stray]
        #expect(offerItem(accept, among: messages).offer == nil)
        #expect(offerItem(accept, among: messages).text == "accept")
        #expect(offerItem(stray, among: messages).offer == nil)
        var deleted = make
        deleted.isDeleted = true
        #expect(MessageItem(deleted, offer: offerItem(make, among: [make]).offer, people: people).offer == nil)
        #expect(MessageItem(incoming("Words"), people: people).offer == nil)
    }

    @Test("The app's policy narrows the answers turn-taking gives, and never widens them")
    func policyNarrows() {
        let make = offerStep(.make, 500, by: asha)
        let noCounter = offerItem(make, among: [make]) { _, _ in [.accept, .decline, .withdraw] }
        #expect(noCounter.offer?.responses == [.accept, .decline])
        let declineOnly = offerItem(make, among: [make]) { _, _ in [.decline] }
        #expect(declineOnly.offer?.responses == [.decline])
        let own = offerStep(.make, 500, by: you, offer: secondOffer)
        let everything = offerItem(own, among: [own]) { _, _ in OfferSummary.Step.allCases }
        #expect(everything.offer?.responses == [.withdraw])
    }

    @Test("The policy hears the offer as it stands and the person it answers for")
    func policyHearsTheOffer() {
        let make = offerStep(.make, 500, by: asha, at: 0)
        let counter = offerStep(.counter, 450, by: you, at: 10)
        let answer = offerStep(.counter, 470, by: asha, at: 20)
        var heard: [(Int, PersonID)] = []
        _ = offerItem(answer, among: [make, counter, answer]) { offer, person in
            heard.append((offer.bidCount, person))
            return offer.responses(for: person)
        }
        #expect(heard.map(\.0) == [3])
        #expect(heard.map(\.1) == [you.id])
    }
}
