import SwiftUI
import Testing
@testable import NamusKitUI

/// An offer's card in a conversation: what it says over and under the amount, and the answers it offers.
@MainActor
struct OfferCardTests {
    private typealias Look = OfferCardLook

    /// A step of ₹4,500 at `state`, from the person or the other side, with the answers the app allows.
    static func offer(
        _ step: OfferSummary.Step = .make,
        state: OfferSummary.State = .open,
        isFromYou: Bool = false,
        responses: [OfferSummary.Step] = [.accept, .counter, .decline, .withdraw],
        subject: Text? = nil
    ) -> OfferSummary {
        OfferSummary(
            id: "offer-1",
            step: step,
            price: Price(amount: 4_500, currencyCode: "INR"),
            state: state,
            isFromYou: isFromYou,
            responses: responses,
            subject: subject
        )
    }

    // MARK: The words

    @Test("Over the amount it says Offer, or Counteroffer for a counter, unless the app gives what it's about")
    func caption() {
        #expect(String(localized: Look.caption(for: .make)) == "Offer")
        #expect(String(localized: Look.caption(for: .counter)) == "Counteroffer")
        #expect(Look.caption(of: Self.offer(.counter)) == Text(Look.caption(for: .counter)))
        let kettle = Text(verbatim: "Steel kettle")
        #expect(Look.caption(of: Self.offer(.counter, subject: kettle)) == kettle, "the app's subject line instead")
    }

    /// Where an offer stands, whose step it is, and the line the card shows under the amount.
    struct StateLine: Sendable, CustomTestStringConvertible {
        let state: OfferSummary.State
        let isFromYou: Bool
        let words: String?

        var testDescription: String {
            "\(state), \(isFromYou ? "yours" : "theirs")"
        }
    }

    @Test(
        "Under the amount it says where the offer stands; nothing on the other side's open offer, whose answers show",
        arguments: [
            StateLine(state: .open, isFromYou: true, words: "Waiting for a reply"),
            StateLine(state: .open, isFromYou: false, words: nil),
            StateLine(state: .countered, isFromYou: false, words: "Countered"),
            StateLine(state: .accepted, isFromYou: true, words: "Accepted"),
            StateLine(state: .declined, isFromYou: false, words: "Declined"),
            StateLine(state: .withdrawn, isFromYou: true, words: "Withdrawn"),
            StateLine(state: .expired, isFromYou: false, words: "Expired")
        ]
    )
    func stateLine(_ expected: StateLine) {
        let offer = Self.offer(state: expected.state, isFromYou: expected.isFromYou)
        #expect(Look.stateWords(of: offer).map { String(localized: $0) } == expected.words)
    }

    @Test("The states an offer ends in are keyed by the offer, so a language can make them agree with it")
    func endingStatesAreKeyed() {
        let keys = [OfferSummary.State.accepted, .declined, .expired].compactMap { state in
            Look.stateWords(of: Self.offer(state: state)).map(\.key)
        }
        #expect(keys == ["offer-state.accepted", "offer-state.declined", "offer-state.expired"])
    }

    @Test("Its answers are named Accept, Counter, Decline and Withdraw")
    func answerTitles() {
        let titles = Look.Answer.allCases.map { String(localized: $0.title) }
        #expect(titles == ["Accept", "Counter", "Decline", "Withdraw"])
        #expect(Look.Answer.allCases.map(\.step) == [.accept, .counter, .decline, .withdraw])
    }

    // MARK: The answers

    @Test("On the other side's open offer, it's the person's turn: Accept, Counter and Decline, in that order")
    func theirTurn() {
        #expect(Look.answers(for: Self.offer()) == [.accept, .counter, .decline])
        let reversed = Self.offer(responses: [.decline, .counter, .accept])
        #expect(Look.answers(for: reversed) == [.accept, .counter, .decline], "in the card's order, not the app's")
    }

    @Test("On the person's own open offer, Withdraw alone: they can't answer themselves")
    func ownOffer() {
        #expect(Look.answers(for: Self.offer(isFromYou: true)) == [.withdraw])
        #expect(Look.answers(for: Self.offer(.counter, isFromYou: true)) == [.withdraw])
    }

    @Test("The app's rules narrow the answers, and never add one that doesn't apply to the offer as it stands")
    func narrowedByTheApp() {
        #expect(Look.answers(for: Self.offer(responses: [.accept, .decline])) == [.accept, .decline], "no counter")
        #expect(Look.answers(for: Self.offer(responses: [.withdraw])).isEmpty, "not theirs to withdraw")
        #expect(Look.answers(for: Self.offer(isFromYou: true, responses: [.accept])).isEmpty, "not theirs to accept")
        #expect(Look.answers(for: Self.offer(responses: [])).isEmpty)
    }

    @Test(
        "An offer that has been countered or has ended takes no answers",
        arguments: [OfferSummary.State.countered, .accepted, .declined, .withdrawn, .expired]
    )
    func endedTakesNoAnswers(state: OfferSummary.State) {
        #expect(Look.answers(for: Self.offer(state: state)).isEmpty)
        #expect(Look.answers(for: Self.offer(state: state, isFromYou: true)).isEmpty)
    }

    // MARK: Drawn

    @Test("Its answers sit side by side, and stack at the accessibility text sizes, inside a narrow phone")
    func answersStack() throws {
        func height(_ textSize: DynamicTypeSize) throws -> Int {
            let card = OfferCard(Self.offer()) { _ in }
            return try ComponentScripts.expectInside(card, textSize: textSize, width: 260).frame.height
        }
        #expect(try height(.accessibility5) > height(.large), "the three answers, one under another")
    }
}
