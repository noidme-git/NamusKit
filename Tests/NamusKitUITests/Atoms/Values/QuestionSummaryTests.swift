import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

struct QuestionSummaryTests {
    @Test("A question with a top answer counts at least that answer, and never below zero", arguments: [
        (0, true, 1),
        (4, true, 4),
        (0, false, 0),
        (-3, false, 0),
        (-3, true, 1)
    ])
    func answerCount(count: Int, hasTopAnswer: Bool, shown: Int) {
        let question = QuestionSummary(
            id: "question",
            question: Text(verbatim: "Does it fold?"),
            topAnswer: hasTopAnswer ? Text(verbatim: "Yes") : nil,
            answerCount: count,
            date: Date(timeIntervalSince1970: 1_000)
        )
        #expect(question.shownAnswerCount == shown)
    }
}
