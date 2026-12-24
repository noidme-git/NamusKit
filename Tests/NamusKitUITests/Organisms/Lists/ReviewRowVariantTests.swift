import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The variant a review was written about, such as the size and colour the writer bought: a caption under the writer
/// and the date, read in the header's one heading after them.
@MainActor
struct ReviewRowVariantTests {
    /// ReviewRowTests' review, about the variant the writer bought.
    static var review: ReviewSummary {
        var review = ReviewRowTests.review
        review.variant = Text(verbatim: "Size M, Navy")
        return review
    }

    @Test(
        "The variant shows under the writer and the date, from the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func underTheWriter(family: Theme.Family, direction: LayoutDirection) throws {
        var review = ReviewRowTests.review
        review.author = ComponentDirection.probe(ComponentDirection.blue)
        review.variant = ComponentDirection.probe(ComponentDirection.red)
        let row = ReviewRow(review, isHelpful: .constant(false)) {}.frame(width: 360)
        let pixels = try ComponentDirection.draw(row, in: family, direction: direction)
        let writer = try #require(pixels.rows(showing: ComponentDirection.blue).last, "the writer draws")
        let variant = try #require(pixels.rows(showing: ComponentDirection.red).first, "the variant draws")
        #expect(variant > writer, "\(family), \(direction): the variant under the writer")
        // Above the review's words, so between the writer and the words: in the header, whose one heading reads it.
        var worded = ReviewRowTests.review
        worded.body = ComponentDirection.probe(ComponentDirection.blue)
        worded.variant = ComponentDirection.probe(ComponentDirection.red)
        let wordedRow = ReviewRow(worded, isHelpful: .constant(false)) {}.frame(width: 360)
        let wordedPixels = try ComponentDirection.draw(wordedRow, in: family, direction: direction)
        let variantEnd = try #require(wordedPixels.rows(showing: ComponentDirection.red).last, "the variant draws")
        let words = try #require(wordedPixels.rows(showing: ComponentDirection.blue).first, "the words draw")
        #expect(variantEnd < words, "\(family), \(direction): the variant above the review's words")
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: row,
            family: family,
            direction: direction
        )
    }

    @Test("Without a variant, nothing shows under the writer: the row is as it was")
    func withoutVariant() throws {
        var review = ReviewRowTests.review
        review.author = ComponentDirection.probe(ComponentDirection.blue)
        let plain = try ComponentDirection.draw(
            ReviewRow(review).frame(width: 360),
            in: .solid,
            direction: .leftToRight
        )
        review.variant = Text(verbatim: "Size M, Navy")
        let varied = try ComponentDirection.draw(
            ReviewRow(review).frame(width: 360),
            in: .solid,
            direction: .leftToRight
        )
        #expect(varied.height > plain.height, "the variant's line adds to the row")
        #expect(plain.rows(showing: ComponentDirection.blue) == varied.rows(showing: ComponentDirection.blue))
    }

    @Test("The variant adds no element of its own: the row applies what it applies without one")
    func addsNoElement() {
        let varied = AppliedAccessibilityReading.values(in: ReviewRow(Self.review).frame(width: 360))
        let plain = AppliedAccessibilityReading.values(in: ReviewRow(ReviewRowTests.review).frame(width: 360))
        #expect(varied.contains(ReviewRowLook.headerAccessibility))
        #expect(ReviewRowLook.headerAccessibility.element == .combined)
        #expect(varied == plain)
    }

    @Test("Drawing a review with its variant writes nothing of it")
    func neverWritten() {
        let log = ComponentLog()
        var review = Self.review
        review.variant = Text(verbatim: "variant-words")
        _ = Stage(ReviewRow(review, isHelpful: .constant(false)) {}.frame(width: 360).log(log.log))
        #expect(!log.sink.entries.contains { $0.message.contains("variant-words") })
        #expect(!log.sink.entries.contains { $0.category == ReviewRowEvents.category })
    }

    @Test(
        "A variant in each script shows whole, wrapping at the largest sizes, inside the row",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { variant in
            ReviewRow(
                ReviewSummary(
                    id: "r",
                    rating: 4,
                    author: Text(verbatim: "Asha"),
                    date: ReviewRowTests.written,
                    variant: variant
                ),
                isHelpful: .constant(false)
            ) {}
        }
    }
}
