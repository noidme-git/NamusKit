import SwiftUI

/// A question people asked about a product, with its top answer: "Does it fit a 15-inch laptop?"
///
/// The app picks the top answer and counts the answers and the people who found it helpful; the kit shows them as
/// given, adding nothing but this person's own Helpful while it's on. ``otherHelpfulCount`` leaves the person reading
/// out: the row counts them while their Helpful is on, so the count follows their tap at once. Where the app's own
/// count holds them, once they've said the answer helped them, the app takes them away, as below. Questions and
/// answers are other people's words: pass them with `Text(verbatim:)`.
///
/// ```swift
/// QuestionSummary(
///     id: question.id,
///     question: Text(verbatim: question.text),
///     topAnswer: Text(verbatim: answer.text),
///     answerCount: question.answerCount,
///     otherHelpfulCount: answer.helpfulVotes - (answer.isHelpfulToMe ? 1 : 0),
///     date: question.date,
///     answeredBy: .purchase
/// )
/// ```
public struct QuestionSummary: Sendable, Equatable, Identifiable {
    /// The question's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The question.
    public var question: Text
    /// The answer the app shows first; nil while it has none.
    public var topAnswer: Text?
    /// How many answers it has.
    public var answerCount: Int
    /// How many other people found the top answer helpful, leaving out the person reading, whom the row counts while
    /// their Helpful is on.
    public var otherHelpfulCount: Int
    /// When the question was asked.
    public var date: Date
    /// What was checked about whoever gave the top answer, such as ``VerificationKind/purchase`` for a buyer or
    /// ``VerificationKind/seller``; nil for nothing.
    public var answeredBy: VerificationKind?

    /// Creates a question's summary.
    ///
    /// - Parameters:
    ///   - id: The question's identifier.
    ///   - question: The question.
    ///   - topAnswer: The answer shown first; none by default.
    ///   - answerCount: How many answers it has; none by default.
    ///   - otherHelpfulCount: How many other people found the top answer helpful, leaving out the person reading;
    ///     none by default.
    ///   - date: When it was asked.
    ///   - answeredBy: What was checked about whoever gave the top answer; nothing by default.
    public init(
        id: String,
        question: Text,
        topAnswer: Text? = nil,
        answerCount: Int = 0,
        otherHelpfulCount: Int = 0,
        date: Date,
        answeredBy: VerificationKind? = nil
    ) {
        self.id = id
        self.question = question
        self.topAnswer = topAnswer
        self.answerCount = answerCount
        self.otherHelpfulCount = otherHelpfulCount
        self.date = date
        self.answeredBy = answeredBy
    }

    /// The answer count the views show: at least one when there's a top answer, and never below zero.
    var shownAnswerCount: Int {
        max(answerCount, topAnswer == nil ? 0 : 1)
    }
}
