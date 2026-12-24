import Foundation
import NamusKitListings
import NamusKitPlaces
import Testing

/// One matcher decides whether a listing meets a query: each word the start of a word in its title or details,
/// its category in the query's or under it, its attributes, its price in the marketplace's currency, and its area.
///
/// ``table`` is the source of truth for every search that matches on the device: ``MatcherAgreementTests`` checks the
/// in-memory service and the centre's saved-search alerts against it.
struct ListingQueryMatchingTests {
    /// One row of the table: a query, a listing, and whether the listing meets the query.
    struct Row: Sendable, CustomTestStringConvertible {
        /// What the row shows, as a test's name.
        let testDescription: String
        let query: ListingQuery
        let listing: Listing
        let matches: Bool

        init(_ description: String, _ query: ListingQuery, _ listing: Listing = ListingQueryMatchingTests.listing(),
             matches: Bool) {
            testDescription = description
            self.query = query
            self.listing = listing
            self.matches = matches
        }
    }

    static let sports = ListingCategory(id: .sample("sports"), title: "Sports")
    static let bicycles = ListingCategory(id: Samples.bicycles, parentID: sports.id, title: "Bicycles")
    static let homes = ListingCategory(id: .sample("homes"), title: "Homes")
    /// The marketplace's catalogue: sports with bicycles under it, and homes.
    static let categories = [sports, bicycles, homes]
    /// The marketplace's currency.
    static let currencyCode = "EUR"

    static let colour = ListingAttribute.Key.sample("colour")
    static let lights = ListingAttribute.Key.sample("lights")
    static let deposit = ListingAttribute.Key.sample("deposit")

    /// The centre of the area rows search around.
    static let centre = point(latitude: 51.5, longitude: 0)

    /// The point `meters` north of ``centre``.
    static func north(_ meters: Double) -> Coordinate {
        point(latitude: 51.5 + meters / 111_195, longitude: 0)
    }

    static func point(latitude: Double, longitude: Double) -> Coordinate {
        guard let point = Coordinate(latitude: latitude, longitude: longitude) else {
            preconditionFailure("A sample point out of range")
        }
        return point
    }

    static func euros(_ amount: Decimal, upTo upperAmount: Decimal? = nil) -> Listing.Pricing {
        Listing.Pricing(amount: amount, upperAmount: upperAmount, currencyCode: currencyCode)
    }

    /// A live bicycle of ``Samples/seller``'s, posted an hour after ``Samples/now``: by default a road bicycle for 450
    /// euros with a 56 cm frame, at the area's centre in region 7.
    static func listing(
        title: String = "Road bicycle, 56 cm frame",
        details: String = "Serviced last spring; new tyres.",
        in category: ListingCategory.ID = Samples.bicycles,
        pricing: Listing.Pricing? = euros(450),
        attributes: [ListingAttribute.Key: AttributeValue] = [Samples.frameSize: .number(56)],
        locality: Listing.Locality? = Listing.Locality(name: "Riverside", regionCode: "region-7", coordinate: centre)
    ) -> Listing {
        Listing(
            id: .sample("listing-1"),
            owner: Samples.seller,
            categoryID: category,
            content: ListingContent(
                title: title, details: details, pricing: pricing, attributes: attributes, locality: locality
            ),
            state: .live,
            postedDate: Samples.hour(1),
            modificationDate: Samples.hour(1)
        )
    }

    /// The table: queries and listings, and whether each listing meets its query.
    static let table: [Row] = textRows + categoryRows + constraintRows + priceRows + areaRows

    static let textRows: [Row] = [
        Row("Every word of the query starts a word of the title", ListingQuery(text: "  ROAD  bicycle "),
            matches: true),
        Row("A word found inside another word doesn't match", ListingQuery(text: "cycle"), matches: false),
        Row("A word may start after a hyphen", ListingQuery(text: "bike"), listing(title: "Folding e-bike"),
            matches: true),
        Row("Words are found in the details too", ListingQuery(text: "tyres"), matches: true),
        Row("Case and accents fold", ListingQuery(text: "CAFE"), listing(title: "Café table"), matches: true),
        Row("Every word must be found", ListingQuery(text: "road boat"), matches: false),
        Row("A Hindi word matches however its nasal is written", ListingQuery(text: "हिंदी"),
            listing(title: "हिन्दी किताबें"), matches: true),
        Row("A Hindi word typed part-way, up to its nasal, matches", ListingQuery(text: "हिन्"),
            listing(title: "हिन्दी किताबें"), matches: true),
        Row("The start of a Hindi word matches", ListingQuery(text: "किताब"), listing(title: "हिन्दी किताबें"),
            matches: true),
        Row("The middle of a Hindi word doesn't match", ListingQuery(text: "ताबें"),
            listing(title: "हिन्दी किताबें"), matches: false),
        Row("A Chinese word inside a title matches", ListingQuery(text: "自行车"), listing(title: "二手自行车"),
            matches: true),
        Row("A Japanese word inside a title matches", ListingQuery(text: "自転車"), listing(title: "中古の自転車"),
            matches: true),
        Row("A Thai word inside a title matches", ListingQuery(text: "จักรยาน"), listing(title: "ขายจักรยานมือสอง"),
            matches: true),
        Row("An emoji right after a word matches", ListingQuery(text: "🎉"), listing(title: "Bicycle party🎉"),
            matches: true)
    ]

    static let categoryRows: [Row] = [
        Row("A search in a category finds its subcategories' listings", ListingQuery(categoryID: sports.id),
            matches: true),
        Row("A search in a category finds its own listings", ListingQuery(categoryID: bicycles.id), matches: true),
        Row("A search in another category doesn't", ListingQuery(categoryID: homes.id), matches: false),
        Row("A search in a subcategory doesn't find its parent's listings", ListingQuery(categoryID: bicycles.id),
            listing(in: sports.id), matches: false)
    ]

    static let constraintRows: [Row] = [
        Row("A choice among the options asked for", ListingQuery(constraints: [colour: .anyOf(["red", "blue"])]),
            listing(attributes: [colour: .choice(["red"])]), matches: true),
        Row("A choice of other options", ListingQuery(constraints: [colour: .anyOf(["red", "blue"])]),
            listing(attributes: [colour: .choice(["green"])]), matches: false),
        Row("No value for an attribute asked for", ListingQuery(constraints: [colour: .anyOf(["red"])]),
            matches: false),
        Row("An empty choice holds every listing", ListingQuery(constraints: [colour: .anyOf([])]), matches: true),
        Row("A number within the span", ListingQuery(constraints: [Samples.frameSize: .between(.init(lower: 54))]),
            matches: true),
        Row("A number outside the span", ListingQuery(constraints: [Samples.frameSize: .between(.init(upper: 54))]),
            matches: false),
        Row("A flag that's on", ListingQuery(constraints: [lights: .isOn]), listing(attributes: [lights: .flag(true)]),
            matches: true),
        Row("A flag that's off", ListingQuery(constraints: [lights: .isOn]),
            listing(attributes: [lights: .flag(false)]), matches: false),
        Row("An amount in the marketplace's currency within the span",
            ListingQuery(constraints: [deposit: .between(.init(upper: 150))]),
            listing(attributes: [deposit: .money(100, currencyCode: "EUR")]), matches: true),
        Row("An amount in another currency", ListingQuery(constraints: [deposit: .between(.init(upper: 150))]),
            listing(attributes: [deposit: .money(100, currencyCode: "USD")]), matches: false)
    ]

    static let priceRows: [Row] = [
        Row("A price within the span", ListingQuery(price: .init(lower: 400, upper: 900)), matches: true),
        Row("A price on the span's edge", ListingQuery(price: .init(upper: 450)), matches: true),
        Row("A price outside the span", ListingQuery(price: .init(upper: 449)), matches: false),
        Row("A price in another currency", ListingQuery(price: .init(lower: 400, upper: 900)),
            listing(pricing: Listing.Pricing(amount: 450, currencyCode: "USD")), matches: false),
        Row("A range that overlaps the span", ListingQuery(price: .init(lower: 14)),
            listing(pricing: euros(12, upTo: 15)), matches: true),
        Row("A range below the span", ListingQuery(price: .init(lower: 16)), listing(pricing: euros(12, upTo: 15)),
            matches: false),
        Row("No price, for a search by price", ListingQuery(price: .init(upper: 500)), listing(pricing: nil),
            matches: false),
        Row("A span open at both ends holds every listing", ListingQuery(price: .init()), listing(pricing: nil),
            matches: true)
    ]

    static let areaRows: [Row] = [
        Row("A listing in the region", ListingQuery(area: .region("region-7")), matches: true),
        Row("A listing in another region", ListingQuery(area: .region("region-8")), matches: false),
        Row("A listing with no place, for a search by region", ListingQuery(area: .region("region-7")),
            listing(locality: nil), matches: false),
        Row("A listing within the radius", ListingQuery(area: .around(centre, radius: .kilometers(1))),
            listing(locality: Listing.Locality(name: "Riverside", coordinate: north(500))), matches: true),
        Row("A listing beyond the radius", ListingQuery(area: .around(centre, radius: .kilometers(1))),
            listing(locality: Listing.Locality(name: "Riverside", coordinate: north(1_500))), matches: false),
        Row("A listing with no point, for a search around one",
            ListingQuery(area: .around(centre, radius: .kilometers(1))),
            listing(locality: Listing.Locality(name: "Riverside", regionCode: "region-7")), matches: false)
    ]

    @Test("A query matches a listing as the table says", arguments: table)
    func matches(_ row: Row) throws {
        let tree = try CategoryTree(Self.categories)
        #expect(row.query.matches(row.listing, in: tree, currencyCode: Self.currencyCode, locale: nil) == row.matches)
    }

    @Test("A search around a point finds a listing beyond the radius but within the tolerance")
    func aroundWithTolerance() throws {
        let query = ListingQuery(area: .around(Self.centre, radius: .kilometers(1)))
        let listing = Self.listing(locality: Listing.Locality(name: "Riverside", coordinate: Self.north(1_500)))
        let tree = try CategoryTree(Self.categories)
        #expect(query.matches(listing, in: tree, currencyCode: Self.currencyCode, locale: nil,
                              areaTolerance: .meters(700)))
        #expect(!query.matches(listing, in: tree, currencyCode: Self.currencyCode, locale: nil,
                               areaTolerance: .meters(400)))
    }

    @Test("With no catalogue, a search in a category finds only that category's listings")
    func noCatalogue() {
        let listing = Self.listing()
        #expect(ListingQuery(categoryID: Self.bicycles.id)
            .matches(listing, in: nil, currencyCode: Self.currencyCode, locale: nil))
        #expect(!ListingQuery(categoryID: Self.sports.id)
            .matches(listing, in: nil, currencyCode: Self.currencyCode, locale: nil))
    }

    @Test("A listing whose category the catalogue lacks is found by a search in that category alone")
    func categoryTheCatalogueLacks() throws {
        let listing = Self.listing(in: .sample("garden"))
        let tree = try CategoryTree(Self.categories)
        #expect(ListingQuery(categoryID: .sample("garden"))
            .matches(listing, in: tree, currencyCode: Self.currencyCode, locale: nil))
        #expect(!ListingQuery(categoryID: Self.sports.id)
            .matches(listing, in: tree, currencyCode: Self.currencyCode, locale: nil))
    }
}
