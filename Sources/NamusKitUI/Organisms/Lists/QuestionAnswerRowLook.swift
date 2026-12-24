import NamusKitCore
import SwiftUI

/// What a question's row reads as, what it offers, what its buttons do, and its words.
///
/// Pure value code but ``helpful(_:id:events:)`` and ``run(_:id:events:handler:)``, which write to the log.
enum QuestionAnswerRowLook {
    /// A button under a question.
    enum Action: CaseIterable, Equatable {
        /// "See All 4 Answers": the app shows every answer.
        case seeAll
        /// "Answer": the app starts the person's own answer.
        case answer
        /// "Report": the app starts reporting the question.
        case report
    }

    /// What VoiceOver hears of the question and when it was asked: one element, as a heading, so the headings rotor
    /// moves from question to question.
    static let questionAccessibility = ViewAccessibility(element: .combined, traits: .isHeader)

    /// How many people the top answer helped, as the row shows it: the others, never fewer than none, and the person
    /// reading while their Helpful is on; none while there's no answer.
    static func helpfulCount(of question: QuestionSummary, isHelpful: Bool) -> Int {
        guard question.topAnswer != nil else { return 0 }
        return HelpfulLook.count(others: question.otherHelpfulCount, isHelpful: isHelpful)
    }

    /// Whether the row offers Helpful: on an answer, where the app lets the person vote (`canVote`).
    static func offersHelpful(_ question: QuestionSummary, canVote: Bool) -> Bool {
        canVote && question.topAnswer != nil
    }

    /// How many answers "See All" counts, where it shows: an answer is shown, more are behind it, and the app shows
    /// them (`canSeeAll`); nil otherwise.
    static func moreAnswers(_ question: QuestionSummary, canSeeAll: Bool) -> Int? {
        guard canSeeAll, question.topAnswer != nil, question.answerCount > 1 else { return nil }
        return question.answerCount
    }

    /// `isHelpful`, as the Helpful chip changes it: each change a person makes is written to `events`, with the
    /// question's `id` redacted, before the app's binding takes it.
    static func helpful(_ isHelpful: Binding<Bool>, id: String, events: QuestionAnswerRowEvents) -> Binding<Bool> {
        Binding {
            isHelpful.wrappedValue
        } set: { isOn in
            events.helpfulToggled(id: id, isOn: isOn)
            isHelpful.wrappedValue = isOn
        }
    }

    /// What `action` does: writes the tap, with the question's `id` redacted, then runs the app's `handler`.
    static func run(_ action: Action, id: String, events: QuestionAnswerRowEvents, handler: () -> Void) {
        switch action {
        case .seeAll: events.allAnswersTapped(id: id)
        case .answer: events.answerTapped(id: id)
        case .report: events.reportTapped(id: id)
        }
        handler()
    }

    /// "No answers yet": in place of the answer under a question no one has answered.
    static var noAnswersWords: LocalizedStringResource {
        LocalizedStringResource(
            "No answers yet",
            bundle: #bundle,
            comment: "Under a question people asked about a product, in place of its answer, while it has none."
        )
    }

    /// "See All 4 Answers": the button under a question's top answer that shows every answer, in the form the count
    /// needs.
    static func seeAllWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "See All \(count) Answers",
            bundle: #bundle,
            comment: """
                A button under the top answer to a question about a product, which shows all its answers, such as \
                See All 4 Answers.
                """
        )
    }

    /// "Answer": the button under a question that starts the person's own answer, keyed apart from answering a call.
    static var answerWords: LocalizedStringResource {
        LocalizedStringResource(
            "question-answer-row.answer",
            defaultValue: "Answer",
            bundle: #bundle,
            comment: """
                A button under a question people asked about a product, which starts the person's own answer to it: \
                to answer the question, not a call.
                """
        )
    }
}

/// What a question's row writes to the log, under "ui.question-answer-row": a person turning Helpful on or off, and
/// tapping See All, Answer and Report, each with the question's identifier redacted. Never the question, its answer or
/// who gave it; its parts write their own.
struct QuestionAnswerRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.question-answer-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person turned Helpful on or off on the top answer to the question `id`.
    func helpfulToggled(id: String, isOn: Bool) {
        log.info("helpfulToggled question=\(redacted: id) isOn=\(isOn)")
    }

    /// A person asked for every answer to the question `id`.
    func allAnswersTapped(id: String) {
        log.info("allAnswersTapped question=\(redacted: id)")
    }

    /// A person started answering the question `id`.
    func answerTapped(id: String) {
        log.info("answerTapped question=\(redacted: id)")
    }

    /// A person tapped Report on the question `id`.
    func reportTapped(id: String) {
        log.info("reportTapped question=\(redacted: id)")
    }
}

/// A question row's lengths where it's drawn: its tokens over the theme's.
struct QuestionAnswerRowMetrics: Hashable {
    /// The space between the row's parts: its question, its answer, its count and its buttons.
    let spacing: CGFloat

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: QuestionAnswerRowTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}
