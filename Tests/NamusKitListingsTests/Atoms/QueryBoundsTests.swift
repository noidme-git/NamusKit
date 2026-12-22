import Foundation
import NamusKitListings
import Testing

/// A span of numbers in a query holds its ends, and an end left open holds everything past it.
struct QueryBoundsTests {
    typealias Bounds = ListingQuery.Bounds

    @Test("A span holds the numbers between its ends, both included")
    func closedSpan() {
        let span = Bounds(lower: 52, upper: 56)
        #expect(span.contains(52))
        #expect(span.contains(54.5))
        #expect(span.contains(56))
        #expect(span.contains(51.99) == false)
        #expect(span.contains(56.01) == false)
    }

    @Test("A span open at one end holds everything past its other end")
    func openSpans() {
        #expect(Bounds(lower: 100).contains(1_000_000))
        #expect(Bounds(lower: 100).contains(99) == false)
        #expect(Bounds(upper: 600).contains(-5))
        #expect(Bounds(upper: 600).contains(601) == false)
        #expect(Bounds().contains(-1_000_000))
    }
}
