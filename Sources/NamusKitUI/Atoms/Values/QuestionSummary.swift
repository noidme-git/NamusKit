import SwiftUI

/// A question people asked about a product, with its top answer: "Does it fit a 15-inch laptop?"
///
/// The app picks the top answer and counts the answers and the people who found it helpful; the kit shows them as
/// given. Questions and answers are other people's words: pass them with `Text(verbatim:)`.
///
/// ```swift
/// QuestionSummary(
///     id: question.id,
///     question: Text(verbatim: question.text),
///     topAnswer: Text(verbatim: answer.text),
///     answerCount: 4,
///     helpfulCount: 12,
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
    /// How many people found the top answer helpful, leaving out the person reading, whom a row counts while their
    /// Helpful is on.
    public var helpfulCount: Int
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
    ///   - helpfulCount: How many others found the top answer helpful, leaving out the person reading; none by default.
    ///   - date: When it was asked.
    ///   - answeredBy: What was checked about whoever gave the top answer; nothing by default.
    public init(
        id: String,
        question: Text,
        topAnswer: Text? = nil,
        answerCount: Int = 0,
        helpfulCount: Int = 0,
        date: Date,
        answeredBy: VerificationKind? = nil
    ) {
        self.id = id
        self.question = question
        self.topAnswer = topAnswer
        self.answerCount = answerCount
        self.helpfulCount = helpfulCount
        self.date = date
        self.answeredBy = answeredBy
    }

    /// The answer count the views show: at least one when there's a top answer, and never below zero.
    var shownAnswerCount: Int {
        max(answerCount, topAnswer == nil ? 0 : 1)
    }
}
