import Foundation
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitPlaces
import Testing

/// What the service finds agrees with the kit's one matcher, `ListingQuery.matches`: a search finds a listing exactly
/// when the matcher says the listing meets the query, in the marketplace's currency and within the policy's area
/// tolerance, whatever the relays carried and narrowed on the way.
///
/// NamusKitListingsTests' table pins the matcher's own answers, and a test target can't import another's, so each row
/// here takes its answer from the matcher rather than stating one. The rows pick listings that each part of what the
/// relays carry decides: the words, the category's path, the attributes with their currencies, the price with its
/// range and bands, and the place. A region's code is the one part that doesn't travel, so a search by a region finds
/// the listings filed in its cell, and one by a region that isn't a cell is unsupported rather than finding none: see
/// ``aSearchByARegionThatIsntACellIsUnsupportedAsNoListingCarriesItsRegion()``.
extension NostrListingServiceTests {
    /// A query, and what the seller posts for it: by default ``Samples/content(details:)`` in bicycles.
    struct MatchingRow: Sendable, CustomTestStringConvertible {
        /// What the row shows, as a test's name.
        let testDescription: String
        let query: ListingQuery
        let category: ListingCategory.ID
        let content: ListingContent

        init(
            _ description: String,
            _ query: ListingQuery,
            in category: ListingCategory.ID = Samples.bicycles,
            _ change: (inout ListingContent) -> Void = { _ in }
        ) {
            testDescription = description
            self.query = query
            self.category = category
            var content = Samples.content()
            change(&content)
            self.content = content
        }
    }

    /// The point `meters` north of ``Samples/square``.
    static func north(_ meters: Double) -> Coordinate {
        let square = Samples.square
        guard let point = Coordinate(latitude: square.latitude + meters / 111_195, longitude: square.longitude) else {
            preconditionFailure("A sample point out of range")
        }
        return point
    }

    static let matchingRows: [MatchingRow] = wordRows + categoryRows + attributeRows + priceRows + areaRows

    /// Words, which the device finds in the title and details the event carries.
    static let wordRows: [MatchingRow] = [
        MatchingRow("Words: each word starts a word of the title", ListingQuery(text: "  ROAD  bicycle ")),
        MatchingRow("Words: a word inside another, as 'cycle' in 'Road bicycle'", ListingQuery(text: "cycle")),
        MatchingRow("Words: a word of the details", ListingQuery(text: "spring")),
        MatchingRow("Words: a Hindi word written with another nasal", ListingQuery(text: "हिंदी")) {
            $0.title = "हिन्दी किताबें"
        },
        MatchingRow("Words: a Thai word inside a title", ListingQuery(text: "จักรยาน")) {
            $0.title = "ขายจักรยานมือสอง"
        }
    ]

    /// Categories, which the relays narrow to the one topic of the search's.
    static let categoryRows: [MatchingRow] = [
        MatchingRow(
            "Category: a search in one, for a listing in one under it",
            ListingQuery(categoryID: Samples.vehicles)
        ),
        MatchingRow(
            "Category: a search in one, for a listing in the one above it",
            ListingQuery(categoryID: Samples.bicycles),
            in: Samples.vehicles
        )
    ]

    /// Attributes, which the device checks in the specs the event carries.
    static let attributeRows: [MatchingRow] = [
        MatchingRow(
            "Attributes: a choice among the options asked for",
            ListingQuery(constraints: [Samples.colours: .anyOf(["red", "blue"])])
        ) { $0.attributes[Samples.colours] = .choice(["red"]) },
        MatchingRow(
            "Attributes: a choice of another option",
            ListingQuery(constraints: [Samples.colours: .anyOf(["blue"])])
        ) { $0.attributes[Samples.colours] = .choice(["red"]) },
        MatchingRow("Attributes: an empty choice", ListingQuery(constraints: [Samples.colours: .anyOf([])])),
        MatchingRow(
            "Attributes: a number within the span",
            ListingQuery(constraints: [Samples.frameSize: .between(.init(lower: 54))])
        ),
        MatchingRow("Attributes: a flag that's on", ListingQuery(constraints: [Samples.serviced: .isOn])) {
            $0.attributes[Samples.serviced] = .flag(true)
        },
        MatchingRow(
            "Attributes: an amount in the marketplace's currency",
            ListingQuery(constraints: [Samples.deposit: .between(.init(upper: 150))])
        ) { $0.attributes[Samples.deposit] = .money(100, currencyCode: "EUR") },
        MatchingRow(
            "Attributes: an amount in another currency",
            ListingQuery(constraints: [Samples.deposit: .between(.init(upper: 150))])
        ) { $0.attributes[Samples.deposit] = .money(100, currencyCode: "USD") }
    ]

    /// Prices, which the relays narrow to the bands a span reaches, when there are few enough.
    static let priceRows: [MatchingRow] = [
        MatchingRow("Price: within a span the bands narrow", ListingQuery(price: .init(lower: 400, upper: 900))),
        MatchingRow("Price: on the span's upper end", ListingQuery(price: .init(upper: 450))),
        MatchingRow("Price: just above the span", ListingQuery(price: .init(upper: 449))),
        MatchingRow(
            "Price: in another currency, for a span the bands don't narrow",
            ListingQuery(price: .init(lower: 400))
        ) { $0.pricing = Listing.Pricing(amount: 450, currencyCode: "USD") },
        MatchingRow("Price: a range whose upper end reaches the span", ListingQuery(price: .init(lower: 14))) {
            $0.pricing = Listing.Pricing(amount: 12, upperAmount: 15, currencyCode: "EUR")
        },
        MatchingRow(
            "Price: a range that reaches the span's one band by its upper end",
            ListingQuery(price: .init(lower: 500, upper: 900))
        ) { $0.pricing = Listing.Pricing(amount: 450, upperAmount: 600, currencyCode: "EUR") },
        MatchingRow("Price: none, for a search by price", ListingQuery(price: .init(upper: 500))) { $0.pricing = nil },
        MatchingRow("Price: none, for a span open at both ends", ListingQuery(price: .init())) { $0.pricing = nil }
    ]

    /// Places, which the relays narrow to the cells around a point, and the device checks by distance.
    static let areaRows: [MatchingRow] = [
        MatchingRow("Area: within the radius", ListingQuery(area: .around(Samples.square, radius: .kilometers(1)))) {
            $0.locality?.coordinate = north(300)
        },
        MatchingRow(
            "Area: well beyond the radius",
            ListingQuery(area: .around(Samples.square, radius: .kilometers(1)))
        ) { $0.locality?.coordinate = north(5_000) }
    ]

    @Test(arguments: matchingRows)
    func aSearchFindsAListingExactlyWhenTheOneMatcherSaysItMatches(_ row: MatchingRow) async throws {
        let service = market.service()
        let posted = try await service.create(in: row.category, row.content, key: Samples.write)
        let asPosted = Listing(
            id: posted.id,
            owner: posted.owner,
            categoryID: row.category,
            content: row.content,
            state: .live,
            modificationDate: Samples.now
        )
        let matches = row.query.matches(
            asPosted,
            in: market.categories,
            currencyCode: Marketplace.indexing.currencyCode,
            locale: nil,
            areaTolerance: AreaListingService.Policy.standard.areaTolerance
        )

        let found = try await service.search(row.query, page: nil).listings.map(\.id)

        #expect(found == (matches ? [posted.id] : []))
    }

    @Test func aSearchByARegionThatIsntACellIsUnsupportedAsNoListingCarriesItsRegion() async throws {
        let service = market.service()
        var content = Samples.content()
        content.locality?.regionCode = "region-7"
        let posted = try await service.create(in: Samples.bicycles, content, key: Samples.write)
        let query = ListingQuery(area: .region("region-7"))
        try #require(query.matches(posted, in: market.categories, currencyCode: "EUR", locale: nil))

        await #expect(throws: ListingsError.unsupported) {
            try await service.search(query, page: nil)
        }
    }

    @Test func aSearchByARegionThatIsACellFindsTheListingsFiledInIt() async throws {
        let service = market.service()
        let posted = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let cell = try #require(Samples.content().locality?.coordinate.map { Geohash($0, length: 5) })
        let elsewhere = try #require(Geohash(rawValue: "9q8yy"))

        let found = try await service.search(ListingQuery(area: .region(cell.rawValue)), page: nil).listings
        let none = try await service.search(ListingQuery(area: .region(elsewhere.rawValue)), page: nil).listings

        #expect(found.map(\.id) == [posted.id])
        #expect(none.isEmpty)
    }
}
