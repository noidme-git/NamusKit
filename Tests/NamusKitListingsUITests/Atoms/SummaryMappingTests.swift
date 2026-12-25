import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI
import Testing

/// A listing as a product card's summary: its title, cover and price, ranges and periods included, and the sponsored
/// mark, which only a paid placement active while the listing is live gives.
@MainActor
struct SummaryMappingTests {
    @Test("The summary has the listing's identifier, its title as written, and its cover read by its caption")
    func titleAndCover() {
        let summary = ProductSummary(Samples.bicycle(), at: Samples.now)
        #expect(summary.id == "bike-1")
        #expect(summary.title == Text(verbatim: "Road bicycle, 56 cm frame"))
        #expect(summary.image == ImageReference(
            id: "https://photos.example/1.jpg", accessibilityLabel: Text(verbatim: "Road bicycle, 56 cm frame")
        ))
        let captioned = Samples.bicycle(photos: [
            Listing.Photo(id: .sample("p"), url: URL(string: "https://photos.example/c.jpg"), caption: "Side view")
        ])
        #expect(ProductSummary(captioned, at: Samples.now).image?.accessibilityLabel == Text(verbatim: "Side view"))
        let notUploaded = Samples.bicycle(photos: [Listing.Photo(id: .sample("p"))])
        #expect(ProductSummary(notUploaded, at: Samples.now).image == nil)
        #expect(summary.stock == .inStock)
    }

    @Test("The cover loads the backend's smaller copy where it keeps one, in the same slot, read the same way")
    func coverThumbnail() {
        let listing = Samples.bicycle(photos: [
            Listing.Photo(
                id: .sample("p"),
                url: URL(string: "https://photos.example/1.jpg"),
                thumbnailURL: URL(string: "https://photos.example/1-small.jpg")
            )
        ])
        #expect(ProductSummary(listing, at: Samples.now).image == ImageReference(
            id: "https://photos.example/1-small.jpg", accessibilityLabel: Text(verbatim: "Road bicycle, 56 cm frame")
        ))
    }

    @Test(
        "The price is one price, a range or a price per period, in the listing's currency",
        arguments: [
            (
                Listing.Pricing(amount: 450, currencyCode: "EUR"),
                Pricing(price: Price(amount: 450, currencyCode: "EUR"))
            ),
            (
                Listing.Pricing(amount: 500, upperAmount: 800, currencyCode: "EUR"),
                Pricing(
                    price: Price(amount: 500, currencyCode: "EUR"),
                    highestPrice: Price(amount: 800, currencyCode: "EUR")
                )
            ),
            (
                Listing.Pricing(amount: 900, currencyCode: "EUR", period: .month),
                Pricing(price: Price(amount: 900, currencyCode: "EUR"), period: .month)
            ),
            (
                Listing.Pricing(amount: 500, upperAmount: 800, currencyCode: "EUR", period: .week),
                Pricing(
                    price: Price(amount: 500, currencyCode: "EUR"),
                    highestPrice: Price(amount: 800, currencyCode: "EUR"),
                    period: .week
                )
            )
        ]
    )
    func price(_ pricing: Listing.Pricing, _ expected: Pricing?) {
        #expect(ProductSummary(Samples.bicycle(pricing: pricing), at: Samples.now).price == expected)
    }

    @Test("A listing with no price shows none")
    func noPrice() {
        #expect(ProductSummary(Samples.bicycle(pricing: nil), at: Samples.now).price == nil)
    }

    @Test(
        "Sponsored only by a paid placement active while the listing is live",
        arguments: [
            (Listing.State.live, true, Listing.Placement.State.active, true),
            (.live, false, .active, false),
            (.live, true, .ended, false),
            (.live, true, .pending, false),
            (.paused, true, .active, false),
            (.closed, true, .active, false)
        ]
    )
    func sponsored(
        _ state: Listing.State,
        _ isPaid: Bool,
        _ placementState: Listing.Placement.State,
        _ expected: Bool
    ) {
        let placement = Listing.Placement(
            id: .sample("place-1"), kind: .sample("top"), isPaid: isPaid, state: placementState,
            startDate: Samples.day(-1), endDate: Samples.day(5)
        )
        let listing = Samples.bicycle(placements: [placement], state: state)
        #expect(ProductSummary(listing, at: Samples.now).isSponsored == expected)
        #expect(ProductSummary(listing, at: Samples.day(6)).isSponsored == false)
    }

    @Test("The app's subtitle, notes and highlights are kept")
    func appParts() {
        let summary = ProductSummary(
            Samples.bicycle(), at: Samples.now, subtitle: Text("Riverside"),
            notes: [Highlight(Text("Negotiable"))], highlights: [Highlight(Text("Paused"))]
        )
        #expect(summary.subtitle == Text("Riverside"))
        #expect(summary.notes == [Highlight(Text("Negotiable"))])
        #expect(summary.highlights == [Highlight(Text("Paused"))])
    }
}
