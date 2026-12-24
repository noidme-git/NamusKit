import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// A listing a conversation carries, as what a chat row says the conversation is about.
@MainActor
struct SubjectMappingTests {
    @Test("The subject is the title as written, the cover by its address with no label, and the price")
    func subject() {
        let reference = Listing.Reference(
            id: .sample("bike-1"), title: "Road bicycle",
            pricing: Listing.Pricing(amount: 500, upperAmount: 800, currencyCode: "EUR", period: .month),
            coverURL: URL(string: "https://photos.example/1.jpg")
        )
        let subject = ThreadSummary.Subject(reference)
        #expect(subject.title == Text(verbatim: "Road bicycle"))
        #expect(subject.image == ImageReference(id: "https://photos.example/1.jpg"))
        #expect(subject.price == Pricing(
            price: Price(amount: 500, currencyCode: "EUR"),
            highestPrice: Price(amount: 800, currencyCode: "EUR"),
            period: .month
        ))
    }

    @Test("A listing with no cover or price has neither on its row")
    func bare() {
        let subject = ThreadSummary.Subject(Listing.Reference(id: .sample("bike-1"), title: "Road bicycle"))
        #expect(subject.image == nil)
        #expect(subject.price == nil)
    }
}
