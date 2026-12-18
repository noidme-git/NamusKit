import NamusKitCore
import SwiftUI

/// A question people asked about a product, with its top answer, how many it helped, and ways to see every answer,
/// to answer it and to report it.
///
/// The row draws the app's ``QuestionSummary`` as it is: the question, and the day it was asked; then the top answer,
/// cut to a few lines with "Read more", with a ``VerificationBadge`` saying what was checked about whoever gave it,
/// such as a buyer; or "No answers yet" while it has none. Given `isHelpful`, a "Helpful" chip under an answer counts the
/// person among those it helped while it's on, and the count, "12 people found this helpful", follows at once, as a
/// review's does. "See all 4 answers" shows where more answers are behind the top one and the app gives
/// `onSeeAllAnswers`; "Answer" and "Report" where it gives theirs.
///
/// ```swift
/// QuestionAnswerRow(question, isHelpful: $isHelpful, onSeeAllAnswers: { open(question) }, onAnswer: {
///     answering = question
/// })
/// ```
///
/// - States: unanswered; answered, by someone checked or not; many answers; helpful to others, and to this person.
/// - Interactions: "Read more" and "Read less"; Helpful on and off; See all; Answer; Report.
///
/// VoiceOver reads the question and its day as one heading, so the headings rotor moves from question to question;
/// then the answer whole, the badge, the count, Helpful as a toggle, and each button by its name. Each control is its
/// own element, which Voice Control and Full Keyboard Access reach by its name. The words wrap at every text size, the
/// buttons wrap onto the next line where they don't fit, and every part starts at the leading edge, so it mirrors in
/// right-to-left languages. Its spacing comes from ``QuestionAnswerRowTokens`` and the theme.
///
/// It writes to the log under "ui.question-answer-row", at info: a person turning Helpful on or off, and tapping See
/// all, Answer and Report, each with the question's identifier redacted. Never the question, its answer or who gave
/// it. Its parts write their own: the answer shown whole or cut, the chip's taps.
///
/// Don't use it for a review: that's a ``ReviewRow``. Don't use it to write a question or an answer: that's the app's
/// form.
///
/// - Made of: the question in the headline role, a ``TimestampText``, an ``ExpandableText``, a ``VerificationBadge``, a
///   `Toggle` in the ``ChipToggleStyle`` with a review's Helpful words, buttons in the ``TextButtonStyle``, in a
///   ``FlowStack``.
/// - Used by: an app's product pages and their questions.
public struct QuestionAnswerRow: View {
    private let question: QuestionSummary
    @Binding private var isHelpful: Bool
    private let canVote: Bool
    private let onSeeAllAnswers: (() -> Void)?
    private let onAnswer: (() -> Void)?
    private let onReport: (() -> Void)?

    /// Creates a question's row.
    ///
    /// - Parameters:
    ///   - question: What the row shows.
    ///   - isHelpful: Whether the person reading found the top answer helpful, which the Helpful chip changes; nil, the
    ///     default, shows no chip, as on the person's own answer.
    ///   - onSeeAllAnswers: What See all does, such as opening the question's page; nil, the default, shows none.
    ///   - onAnswer: What Answer does, such as opening the app's answer form; nil, the default, shows none.
    ///   - onReport: What Report does, such as opening the app's report form; nil, the default, shows none.
    public init(
        _ question: QuestionSummary,
        isHelpful: Binding<Bool>? = nil,
        onSeeAllAnswers: (() -> Void)? = nil,
        onAnswer: (() -> Void)? = nil,
        onReport: (() -> Void)? = nil
    ) {
        self.question = question
        _isHelpful = isHelpful ?? .constant(false)
        canVote = isHelpful != nil
        self.onSeeAllAnswers = onSeeAllAnswers
        self.onAnswer = onAnswer
        self.onReport = onReport
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let metrics = QuestionAnswerRowMetrics(theme.components.questionAnswerRow, in: theme)
        let events = QuestionAnswerRowEvents(log: log)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                question.question
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                TimestampText(question.date, style: .date)
                    .textRole(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(QuestionAnswerRowLook.questionAccessibility)
            answer
            footer(events: events)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// The top answer and its badge, or "No answers yet".
    @ViewBuilder
    private var answer: some View {
        if let answer = question.topAnswer {
            ExpandableText(answer)
            if let answeredBy = question.answeredBy {
                VerificationBadge(answeredBy, showsCaption: true)
            }
        } else {
            Text(QuestionAnswerRowLook.noAnswersWords)
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// How many people the top answer helped, then Helpful, See all, Answer and Report, wrapping where they don't fit.
    @ViewBuilder
    private func footer(events: QuestionAnswerRowEvents) -> some View {
        let offersHelpful = QuestionAnswerRowLook.offersHelpful(question, canVote: canVote)
        let count = QuestionAnswerRowLook.helpfulCount(of: question, isHelpful: isHelpful)
        let more = QuestionAnswerRowLook.moreAnswers(question, canSeeAll: onSeeAllAnswers != nil)
        if count > 0 {
            Text(ReviewRowLook.helpfulCountWords(count))
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        if offersHelpful || more != nil || onAnswer != nil || onReport != nil {
            FlowStack(spacing: \.small) {
                if offersHelpful {
                    Toggle(isOn: QuestionAnswerRowLook.helpful($isHelpful, id: question.id, events: events)) {
                        Text(ReviewRowLook.helpfulWords)
                    }
                    .toggleStyle(.chip)
                }
                if let more {
                    button(.seeAll, Text(QuestionAnswerRowLook.seeAllWords(more)), handler: onSeeAllAnswers, events)
                }
                button(.answer, Text(QuestionAnswerRowLook.answerWords), handler: onAnswer, events)
                button(.report, Text(ReviewRowLook.reportWords), handler: onReport, events)
            }
        }
    }

    /// A button saying `words` that runs `action`, where the app gives its `handler`; nothing where it doesn't.
    @ViewBuilder
    private func button(
        _ action: QuestionAnswerRowLook.Action,
        _ words: Text,
        handler: (() -> Void)?,
        _ events: QuestionAnswerRowEvents
    ) -> some View {
        if let handler {
            Button {
                QuestionAnswerRowLook.run(action, id: question.id, events: events, handler: handler)
            } label: {
                words
            }
            .buttonStyle(TextButtonStyle())
        }
    }
}

#Preview {
    @Previewable @State var isHelpful = false
    ThemesPreview {
        VStack(alignment: .leading, spacing: 24) {
            QuestionAnswerRow(
                QuestionSummary(
                    id: "fit",
                    question: Text(verbatim: "Does it fit a 15-inch laptop?"),
                    topAnswer: Text(verbatim: "Yes, mine fits with room for its charger."),
                    answerCount: 4,
                    helpfulCount: 12,
                    date: .now,
                    answeredBy: .purchase
                ),
                isHelpful: $isHelpful,
                onSeeAllAnswers: {},
                onAnswer: {},
                onReport: {}
            )
            QuestionAnswerRow(
                QuestionSummary(id: "wash", question: Text(verbatim: "Can it go in a washing machine?"), date: .now),
                onAnswer: {}
            )
        }
        .frame(width: 320)
    }
}
