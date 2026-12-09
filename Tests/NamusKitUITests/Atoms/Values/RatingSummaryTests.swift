import Testing
@testable import NamusKitUI

struct RatingSummaryTests {
    @Test("An average off the scale is pulled onto it", arguments: [
        (4.3, 4.3),
        (0, 0),
        (5, 5),
        (7.5, 5),
        (-1, 0)
    ] as [(Double, Double)])
    func average(given: Double, kept: Double) {
        #expect(RatingSummary(average: given, count: 10).average == kept)
    }

    @Test("An average that isn't finite counts as 0", arguments: [Double.nan, .infinity, -.infinity])
    func averageNotFinite(given: Double) {
        #expect(RatingSummary(average: given, count: 10).average == 0)
    }

    @Test("The average follows the summary's own scale")
    func averageOnAnotherScale() {
        #expect(RatingSummary(average: 8.5, count: 3, maximum: 10).average == 8.5)
        #expect(RatingSummary(average: 12, count: 3, maximum: 10).average == 10)
    }

    @Test("A scale below 1 is treated as 1")
    func smallScale() {
        let summary = RatingSummary(average: 3, count: 1, maximum: 0)
        #expect(summary.maximum == 1)
        #expect(summary.average == 1)
    }

    @Test("A negative count counts as none, and a summary of none is empty")
    func count() {
        #expect(RatingSummary(average: 0, count: -4).count == 0)
        #expect(RatingSummary(average: 0, count: -4).isEmpty)
        #expect(RatingSummary(average: 0, count: 0).isEmpty)
        #expect(!RatingSummary(average: 4, count: 1).isEmpty)
    }

    @Test("The distribution keeps only ratings on the scale with a vote")
    func distribution() {
        let summary = RatingSummary(average: 4, count: 9, distribution: [0: 2, 1: 1, 3: 0, 4: -2, 5: 6, 6: 3])
        #expect(summary.distribution == [1: 1, 5: 6])
    }

    @Test("A rating's share is its votes over all the votes in the distribution")
    func share() {
        let summary = RatingSummary(average: 4.2, count: 10, distribution: [5: 5, 4: 3, 3: 1, 1: 1])
        #expect(summary.share(ofRating: 5) == 0.5)
        #expect(summary.share(ofRating: 4) == 0.3)
        #expect(summary.share(ofRating: 2) == 0)
        #expect(summary.share(ofRating: 9) == 0)
        let total = (1...5).map { summary.share(ofRating: $0) }.reduce(0, +)
        #expect(abs(total - 1) < 1e-12)
    }

    @Test("Without a distribution every share is 0")
    func shareWithoutDistribution() {
        let summary = RatingSummary(average: 4.2, count: 10)
        #expect((1...5).allSatisfy { summary.share(ofRating: $0) == 0 })
    }

    @Test("Shares of very large counts don't overflow")
    func largeCounts() {
        let summary = RatingSummary(average: 4.5, count: .max, distribution: [5: .max, 4: .max])
        #expect(summary.share(ofRating: 5) == 0.5)
    }
}
