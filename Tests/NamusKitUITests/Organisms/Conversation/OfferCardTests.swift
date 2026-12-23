import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// An offer's card in a conversation: what it says over and under the amount, the answers it offers, what VoiceOver
/// reads of it and what it writes to the log.
@MainActor
struct OfferCardTests {
    private typealias Look = OfferCardLook
    typealias Written = LogCoverageTests.Written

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

    // MARK: Read and written

    /// A step of the offer, and what VoiceOver reads of its words.
    struct Reading: Sendable, CustomTestStringConvertible {
        let step: OfferSummary.Step
        let state: OfferSummary.State
        let isFromYou: Bool
        let words: String

        var testDescription: String {
            "\(step), \(state), \(isFromYou ? "yours" : "theirs")"
        }
    }

    @Test(
        "VoiceOver reads the caption, the amount and where the offer stands as one element, in that order",
        arguments: [
            Reading(
                step: .make,
                state: .open,
                isFromYou: true,
                words: "Offer, 4,500 Indian rupees, Waiting for a reply"
            ),
            Reading(step: .counter, state: .open, isFromYou: false, words: "Counteroffer, 4,500 Indian rupees"),
            Reading(step: .make, state: .accepted, isFromYou: false, words: "Offer, 4,500 Indian rupees, Accepted")
        ]
    )
    func reading(_ expected: Reading) {
        let offer = Self.offer(expected.step, state: expected.state, isFromYou: expected.isFromYou)
        let accessibility = Look.accessibility(of: offer)
        #expect(accessibility.element == .ignoringParts)
        #expect(AccessibilityWords(accessibility).label == expected.words)
    }

    @Test("Where the app gives what the offer is about, VoiceOver reads it in place of the caption, as it shows")
    func readingWithSubject() {
        let offer = Self.offer(isFromYou: true, subject: Text(verbatim: "Steel kettle"))
        let words = AccessibilityWords(Look.accessibility(of: offer)).label
        #expect(words == "Steel kettle, 4,500 Indian rupees, Waiting for a reply")
    }

    /// The card's words and its answers were read as SwiftUI joined them, with nothing to say what the card is.
    @Test("Drawn, it's a group: its words one element, then each answer its own button, which answers through the card")
    func drawn() throws {
        let log = ComponentLog()
        var answered: [OfferSummary.Step] = []
        let offer = Self.offer()
        let drawn = DrawnAccessibility(OfferCard(offer) { answered.append($0) }.frame(width: 320).log(log.log))
        #expect(drawn.applied.contains(Look.cardAccessibility))
        let words = AccessibilityWords(Look.accessibility(of: offer))
        #expect(drawn.applied.contains { $0.element == .ignoringParts && AccessibilityWords($0) == words })
        for answer in [Look.Answer.accept, .counter, .decline] {
            try drawn.activate { $0.activation == ViewAccessibility.ActionValue(answer) }
        }
        #expect(answered == [.accept, .counter, .decline])
        #expect(log.written.filter { $0.level == .info } == [
            Written(.info, "answered step=accept"),
            Written(.info, "answered step=counter"),
            Written(.info, "answered step=decline")
        ])
        let ended = DrawnAccessibility(
            OfferCard(Self.offer(state: .accepted)) { answered.append($0) }.frame(width: 320)
        )
        #expect(throws: DrawnAccessibility.Missing.self) { try ended.activate { $0.activation != nil } }
        #expect(answered.count == 3, "an offer that has ended takes no answers")
    }

    @Test("It writes the state it shows, as it appears and as it changes, and each answer; never the amount or subject")
    func logged() {
        let log = ComponentLog()
        func card(_ state: OfferSummary.State) -> some View {
            OfferCard(Self.offer(state: state, subject: Text(verbatim: "Steel kettle"))) { _ in }
                .frame(width: 320)
                .log(log.log)
        }
        let stage = Stage(card(.open))
        stage.show(card(.accepted))
        Look.respond(.withdraw, events: OfferCardEvents(log: log.log)) { _ in }
        #expect(log.written == [
            Written(.debug, "shown state=open isFromYou=false"),
            Written(.debug, "shown state=accepted isFromYou=false"),
            Written(.info, "answered step=withdraw")
        ])
        #expect(!log.written.contains { $0.message.contains("4500") || $0.message.contains("4,500") })
        #expect(!log.written.contains { $0.message.contains("kettle") })
    }

    @Test("Each answer runs the app's onRespond with its step once it has written it")
    func respond() {
        let log = ComponentLog()
        var steps: [OfferSummary.Step] = []
        Look.respond(.counter, events: OfferCardEvents(log: log.log)) { step in
            #expect(log.written == [Written(.info, "answered step=counter")], "written first")
            steps.append(step)
        }
        #expect(steps == [.counter])
    }

    // MARK: Tokens

    @Test("The space between its parts comes from the offer card tokens, over the theme's extra-small space")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(OfferCardSpacing(OfferCardTokens(), in: theme).spacing == theme.spacing.xSmall)
        let custom = OfferCardSpacing(OfferCardTokens(spacing: 6), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(OfferCardTokens(spacing: 4).overridden(by: OfferCardTokens()).spacing == 4)
        #expect(OfferCardTokens(spacing: 4).overridden(by: OfferCardTokens(spacing: 8)).spacing == 8)
    }

    @Test("A part of the app gives its offer cards their own space, over the theme's components")
    func tokensFromTheEnvironment() {
        var environment = EnvironmentValues()
        environment.theme = Theme(components: Theme.Components(offerCard: OfferCardTokens(spacing: 2)))
        #expect(environment.resolvedTheme.components.offerCard == OfferCardTokens(spacing: 2))
        environment.componentOverrides = Theme.Components(offerCard: OfferCardTokens(spacing: 10))
        #expect(environment.resolvedTheme.components.offerCard == OfferCardTokens(spacing: 10))
        #expect(environment.componentOverrides.overriddenNames == ["offerCard"])
    }
}
