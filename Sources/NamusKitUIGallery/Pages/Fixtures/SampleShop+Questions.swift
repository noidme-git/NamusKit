import NamusKitUI
import SwiftUI

extension SampleShop {
    /// Buyers' questions about `product`, each with its most helpful answer: two about the featured kurta, its fit and
    /// its wash; none for a product the sample knows less of.
    static func questions(of product: SampleProduct) -> [QuestionSummary] {
        guard product.id == featured.id else { return [] }
        return [
            QuestionSummary(
                id: "q-fit",
                question: Text(verbatim: "Is it a loose fit or true to size?"),
                topAnswer: Text(verbatim: "True to size, a little roomy at the chest. I took my usual M."),
                answerCount: 3,
                otherHelpfulCount: 18,
                date: Date(timeIntervalSince1970: 1_764_000_000),
                answeredBy: .purchase
            ),
            QuestionSummary(
                id: "q-wash",
                question: Text(verbatim: "Does the colour run in the first wash?"),
                topAnswer: Text(verbatim: "Wash it cold and on its own the first time. Mine didn't run after that."),
                answerCount: 1,
                otherHelpfulCount: 6,
                date: Date(timeIntervalSince1970: 1_763_000_000),
                answeredBy: .seller
            )
        ]
    }
}
