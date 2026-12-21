import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct QuestionAnswerRowTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = QuestionAnswerRowLook

    /// A question a buyer answered, with more answers behind it, that has helped twelve other people.
    static let answered = QuestionSummary(
        id: "q-fit",
        question: Text(verbatim: "Does it fit a 15-inch laptop?"),
        topAnswer: Text(verbatim: "Yes, mine fits with room for its charger."),
        answerCount: 4,
        otherHelpfulCount: 12,
        date: Date(timeIntervalSince1970: 1_765_000_000),
        answeredBy: .purchase
    )

    /// A question no one has answered yet.
    static let unanswered = QuestionSummary(
        id: "q-wash",
        question: Text(verbatim: "Can it go in a washing machine?"),
        date: Date(timeIntervalSince1970: 1_765_000_000)
    )

    @Test("Helpful counts the person among those the answer helped while it's on, and never fewer than none")
    func helpfulCount() {
        #expect(Look.helpfulCount(of: Self.answered, isHelpful: false) == 12)
        #expect(Look.helpfulCount(of: Self.answered, isHelpful: true) == 13)
        var odd = Self.answered
        odd.otherHelpfulCount = -3
        #expect(Look.helpfulCount(of: odd, isHelpful: false) == 0)
    }

    /// The count was named as a total, so an app passed its server's, which already held the person reading once
    /// they'd said the answer helped them, and the row counted them twice: 13 people for 12.
    @Test("An app's total that holds the person reading, less them, shows that total with Helpful on and one fewer off")
    func helpfulTotalWithTheReader() {
        let helpfulVotes = 12
        let isHelpfulToMe = true
        var question = Self.answered
        question.otherHelpfulCount = helpfulVotes - (isHelpfulToMe ? 1 : 0)
        #expect(Look.helpfulCount(of: question, isHelpful: isHelpfulToMe) == helpfulVotes)
        #expect(Look.helpfulCount(of: question, isHelpful: false) == helpfulVotes - 1)
    }

    @Test("What it offers: Helpful only on an answer; See all only where there are more answers than the one shown")
    func offers() {
        #expect(Look.offersHelpful(Self.answered, canVote: true))
        #expect(!Look.offersHelpful(Self.answered, canVote: false), "the app gave no binding, as on its own answer")
        #expect(!Look.offersHelpful(Self.unanswered, canVote: true), "nothing to find helpful yet")
        #expect(Look.moreAnswers(Self.answered, canSeeAll: true) == 4)
        #expect(Look.moreAnswers(Self.answered, canSeeAll: false) == nil)
        var one = Self.answered
        one.answerCount = 1
        #expect(Look.moreAnswers(one, canSeeAll: true) == nil, "the one answer is already shown")
        #expect(Look.moreAnswers(Self.unanswered, canSeeAll: true) == nil)
    }

    @Test("Helpful, See all, Answer and Report are each written at info with the question redacted, then run")
    func actions() {
        let log = ComponentLog()
        let events = QuestionAnswerRowEvents(log: log.log)
        let isHelpful = HeldValue(false)
        Look.helpful(isHelpful.binding, id: "q-fit", events: events).wrappedValue = true
        #expect(isHelpful.value)
        var ran: [Look.Action] = []
        for action in Look.Action.allCases {
            Look.run(action, id: "q-fit", events: events) { ran.append(action) }
        }
        #expect(ran == Look.Action.allCases)
        #expect(log.written == [
            Written(.info, "helpfulToggled question=<redacted> isOn=true"),
            Written(.info, "allAnswersTapped question=<redacted>"),
            Written(.info, "answerTapped question=<redacted>"),
            Written(.info, "reportTapped question=<redacted>")
        ])
    }

    @Test("Its words: No answers yet, See all with the count, Answer keyed apart from a call's; a review's Helpful")
    func words() {
        #expect(String(localized: Look.noAnswersWords) == "No answers yet")
        #expect(String(localized: Look.seeAllWords(12)) == "See all 12 answers")
        #expect(String(localized: Look.answerWords) == "Answer")
        #expect(Look.answerWords.key == "question-answer-row.answer")
        #expect(String(localized: HelpfulLook.words) == "Helpful")
        #expect(String(localized: ReviewRowLook.reportWords) == "Report")
    }

    @Test("VoiceOver reads the question and when it was asked as one heading, then the answer and its controls")
    func accessibility() {
        let isHelpful = HeldValue(false)
        let answered = AppliedAccessibilityReading.values(
            in: QuestionAnswerRow(
                Self.answered,
                isHelpful: isHelpful.binding,
                onSeeAllAnswers: {},
                onAnswer: {},
                onReport: {}
            )
            .frame(width: 360)
        )
        #expect(answered.filter { $0 == Look.questionAccessibility }.count == 1)
        #expect(answered.contains(ButtonChromeLook.labelAccessibility), "See all, Answer and Report are buttons")
        let unanswered = AppliedAccessibilityReading.values(
            in: QuestionAnswerRow(Self.unanswered, onAnswer: {}).frame(width: 360)
        )
        #expect(unanswered.filter { $0 == Look.questionAccessibility }.count == 1)
    }

    @Test("The space between its parts comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(QuestionAnswerRowMetrics(QuestionAnswerRowTokens(), in: theme).spacing == theme.spacing.small)
        let custom = QuestionAnswerRowMetrics(QuestionAnswerRowTokens(spacing: 4), in: theme)
        #expect(custom.spacing == (4 * theme.density.scale).rounded())
        let overridden = QuestionAnswerRowTokens(spacing: 4).overridden(by: QuestionAnswerRowTokens())
        #expect(overridden == QuestionAnswerRowTokens(spacing: 4))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            QuestionAnswerRow(Self.answered, isHelpful: .constant(true), onSeeAllAnswers: {}, onAnswer: {})
                .frame(width: 360)
                .padding(20),
            width: 400,
            height: 400,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            QuestionAnswerRow(Self.answered, isHelpful: .constant(false), onSeeAllAnswers: {}, onReport: {}),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
