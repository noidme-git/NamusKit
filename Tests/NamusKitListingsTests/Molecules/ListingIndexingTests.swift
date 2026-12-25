import Foundation
import NamusKitListings
import NamusKitPlaces
import Testing

/// A listing's topics are its category and every one above it, as slugs; its price labels are the bands its price
/// reaches, from the catalogue's bands or, with no catalogue, the standard 1-2-5 ones; and a search is narrowed by
/// the bands its span reaches, at most twelve of them; and its area is read as cells listings are filed in.
struct ListingIndexingTests {
    static let sports = ListingCategory(id: .sample("sports"), title: "Sports")
    static let bicycles = ListingCategory(id: .sample("bicycles"), parentID: sports.id, title: "Bicycles")
    static let road = ListingCategory(id: .sample("road-bicycles-2"), parentID: bicycles.id, title: "Road")
    /// A category whose identifier isn't a slug, and one under it.
    static let tandems = ListingCategory(id: .sample("Tandems"), parentID: bicycles.id, title: "Tandems")
    static let tandemParts = ListingCategory(id: .sample("tandem-parts"), parentID: tandems.id, title: "Parts")

    /// The indexing in euros with no catalogue, so with the standard bands.
    static let standard = ListingIndexing(currencyCode: "EUR")
    /// The indexing in euros with a catalogue whose bands start at 1,000.
    static let catalogue = ListingIndexing(currencyCode: "EUR", priceBands: [20_000, 1_000, 5_000, 1_000])

    static func euros(_ amount: Decimal, upTo upperAmount: Decimal? = nil) -> Listing.Pricing {
        Listing.Pricing(amount: amount, upperAmount: upperAmount, currencyCode: "EUR")
    }

    // MARK: Topics

    @Test("A listing's topics are its category and every one above it, from the top down")
    func topicsIncludeAncestors() throws {
        let tree = try CategoryTree([Self.sports, Self.bicycles, Self.road])
        #expect(Self.standard.topics(for: Self.road.id, in: tree) == ["sports", "bicycles", "road-bicycles-2"])
        #expect(Self.standard.topics(for: Self.sports.id, in: tree) == ["sports"])
        #expect(Self.standard.topic(for: Self.bicycles.id) == "bicycles")
    }

    @Test("A category is a topic only as a slug: lowercase ASCII letters, digits and hyphens, at most 64 of them")
    func topicsAreSlugs() throws {
        #expect(Self.standard.topic(for: .sample(String(repeating: "a", count: 64))) != nil)
        #expect(Self.standard.topic(for: .sample(String(repeating: "a", count: 65))) == nil)
        #expect(Self.standard.topic(for: .sample("Tandems")) == nil)
        #expect(Self.standard.topic(for: .sample("road_bicycles")) == nil)
        #expect(Self.standard.topic(for: .sample("vélos")) == nil)
        let tree = try CategoryTree([Self.sports, Self.bicycles, Self.tandems, Self.tandemParts])
        #expect(Self.standard.topics(for: Self.tandemParts.id, in: tree) == nil)
        #expect(Self.standard.topics(for: .sample("unknown"), in: tree) == nil)
    }

    // MARK: Bands

    @Test("With no catalogue, the bands are 0, then 1, 2 and 5 times each power of ten, up to 10^8")
    func standardBandsOneTwoFive() {
        let expected: [Decimal] = [
            0, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000, 2_000, 5_000, 10_000, 20_000, 50_000,
            100_000, 200_000, 500_000, 1_000_000, 2_000_000, 5_000_000,
            10_000_000, 20_000_000, 50_000_000, 100_000_000
        ]
        #expect(ListingIndexing.standardPriceBands == expected)
        #expect(Self.standard.priceBands == expected)
    }

    @Test("A catalogue's bands are taken in order, once each, in place of the standard ones")
    func catalogueBands() {
        #expect(Self.catalogue.priceBands == [1_000, 5_000, 20_000])
        #expect(ListingIndexing(currencyCode: "EUR", priceBands: []).priceBands.isEmpty)
    }

    @Test("A price is labelled with the band it's in, a floor included and the next floor not")
    func bandForPrice() {
        #expect(Self.standard.labels(for: Self.euros(0)) == ["price:EUR:0"])
        #expect(Self.standard.labels(for: Self.euros(0.99)) == ["price:EUR:0"])
        #expect(Self.standard.labels(for: Self.euros(1)) == ["price:EUR:1"])
        #expect(Self.standard.labels(for: Self.euros(199_999.99)) == ["price:EUR:100000"])
        #expect(Self.standard.labels(for: Self.euros(200_000)) == ["price:EUR:200000"])
        #expect(Self.standard.labels(for: Self.euros(100_000_000)) == ["price:EUR:100000000"])
        #expect(Self.standard.labels(for: Self.euros(900_000_000)) == ["price:EUR:100000000"])
    }

    @Test("A range is labelled with every band it reaches")
    func bandsOfARange() {
        #expect(Self.standard.labels(for: Self.euros(12, upTo: 15)) == ["price:EUR:10"])
        #expect(Self.standard.labels(for: Self.euros(150, upTo: 200)) == ["price:EUR:100", "price:EUR:200"])
        #expect(Self.catalogue.labels(for: Self.euros(500, upTo: 6_000)) == ["price:EUR:1000", "price:EUR:5000"])
    }

    @Test("A catalogue's bands label prices from its lowest floor up; a price below it has no label")
    func catalogueBandsAtTheirEdges() {
        #expect(Self.catalogue.labels(for: Self.euros(999.99)).isEmpty)
        #expect(Self.catalogue.labels(for: Self.euros(1_000)) == ["price:EUR:1000"])
        #expect(Self.catalogue.labels(for: Self.euros(4_999.99)) == ["price:EUR:1000"])
        #expect(Self.catalogue.labels(for: Self.euros(5_000)) == ["price:EUR:5000"])
        #expect(Self.catalogue.labels(for: Self.euros(1_000_000)) == ["price:EUR:20000"])
        #expect(ListingIndexing(currencyCode: "EUR", priceBands: []).labels(for: Self.euros(450)).isEmpty)
    }

    @Test("A price in another currency, or no price, has no label")
    func otherCurrencyNoLabel() {
        #expect(Self.standard.labels(for: Listing.Pricing(amount: 450, currencyCode: "USD")).isEmpty)
        #expect(Self.standard.labels(for: nil).isEmpty)
    }

    // MARK: Searches

    @Test("A span is narrowed by every band it reaches, its upper end included")
    func bandsOverlapping() {
        #expect(Self.standard.labels(overlapping: .init(lower: 100_000, upper: 300_000))
                    == ["price:EUR:100000", "price:EUR:200000"])
        #expect(Self.standard.labels(overlapping: .init(lower: 100_000, upper: 200_000))
                    == ["price:EUR:100000", "price:EUR:200000"])
        #expect(Self.standard.labels(overlapping: .init(lower: 100_000, upper: 199_999.99)) == ["price:EUR:100000"])
        #expect(Self.standard.labels(overlapping: .init(lower: 200_000, upper: 200_000)) == ["price:EUR:200000"])
        #expect(Self.standard.labels(overlapping: .init(upper: 4)) == ["price:EUR:0", "price:EUR:1", "price:EUR:2"])
        #expect(Self.catalogue.labels(overlapping: .init(lower: 1_000, upper: 5_000))
                    == ["price:EUR:1000", "price:EUR:5000"])
        #expect(Self.catalogue.labels(overlapping: .init(lower: 30_000)) == ["price:EUR:20000"])
    }

    @Test("A span over more than twelve bands isn't narrowed, nor is one open at both ends")
    func tooManyGivesNil() {
        let twelve = Self.standard.labels(overlapping: .init(lower: 10, upper: 50_000))
        #expect(twelve?.count == 12)
        #expect(Self.standard.labels(overlapping: .init(lower: 5, upper: 50_000)) == nil)
        #expect(Self.standard.labels(overlapping: .init(upper: 50_000)) == nil)
        #expect(Self.standard.labels(overlapping: .init()) == nil)
        let two = ListingIndexing(currencyCode: "EUR", maximumLabels: 2)
        #expect(two.labels(overlapping: .init(lower: 100_000, upper: 300_000))?.count == 2)
        #expect(two.labels(overlapping: .init(lower: 100_000, upper: 600_000)) == nil)
    }

    @Test("A span reaching below the lowest band, one holding no price, or bands left empty, isn't narrowed")
    func spansThatCantBeNarrowed() {
        #expect(Self.catalogue.labels(overlapping: .init(upper: 5_000)) == nil)
        #expect(Self.catalogue.labels(overlapping: .init(lower: 500, upper: 5_000)) == nil)
        #expect(Self.standard.labels(overlapping: .init(lower: -10, upper: 5)) == nil)
        #expect(Self.standard.labels(overlapping: .init(lower: 500, upper: 400)) == nil)
        #expect(ListingIndexing(currencyCode: "EUR", priceBands: []).labels(overlapping: .init(upper: 500)) == nil)
    }

    @Test("A listing whose price the matcher finds within a span always shares a label with the span's")
    func labelsAgreeWithTheMatcher() {
        let amounts: [Decimal] = [0, 0.5, 1, 4.99, 5, 99, 100, 150, 999, 1_000, 4_999, 5_000, 19_999, 20_000, 75_000]
        let ends: [Decimal?] = [nil, 0, 1, 5, 99, 100, 1_000, 5_000, 20_000, 100_000]
        for indexing in [Self.standard, Self.catalogue] {
            for amount in amounts {
                for upTo in [nil, amount * 3] {
                    let pricing = Self.euros(amount, upTo: upTo)
                    let listing = ListingQueryMatchingTests.listing(pricing: pricing)
                    let listingLabels = Set(indexing.labels(for: pricing))
                    for lower in ends {
                        for upper in ends {
                            let span = ListingQuery.Bounds(lower: lower, upper: upper)
                            guard let spanLabels = indexing.labels(overlapping: span),
                                  ListingQuery(price: span).matches(listing, in: nil, currencyCode: "EUR", locale: nil)
                            else { continue }
                            #expect(!listingLabels.isDisjoint(with: spanLabels), "\(amount) \(span)")
                        }
                    }
                }
            }
        }
    }
}

// MARK: Cells

/// The cells a search asks a backend for are cells listings are filed in, from length 3 to 6.
extension ListingIndexingTests {
    /// The search of `area`'s cells, as the standard indexing gives them, within a budget of 40.
    static func cover(_ area: ListingQuery.Area?) -> AreaCover {
        standard.cover(of: ListingQuery(area: area), budget: 40)
    }

    @Test(
        "A region whose code is a cell listings are filed in, from 3 to 6 long, is read as that cell",
        arguments: ["u28", "u281", "u281z", "u281zx"]
    )
    func aRegionIsReadAsItsCell(_ code: String) throws {
        let cell = try #require(Geohash(rawValue: code))

        #expect(Self.cover(.region(code)) == AreaCover(cells: [cell]))
    }

    @Test(
        "A region of a cell no listing is filed in, shorter than 3 or longer than 6, or no cell, is read everywhere",
        arguments: ["u", "u2", "u281zxy", "u281zxyz", "not a cell"]
    )
    func aRegionOfNoFilingLengthIsReadEverywhere(_ code: String) {
        #expect(Self.cover(.region(code)) == .everywhere)
    }

    @Test func noAreaIsReadEverywhere() {
        #expect(Self.cover(nil) == .everywhere)
    }

    @Test("An app's own region is read as those of its cells listings are filed in")
    func anAppsRegionKeepsItsCellsOfAFilingLength() throws {
        let cells = try ["u2", "u28", "u281zxy", "u29"].map { try #require(Geohash(rawValue: $0)) }

        let cover = Self.standard.cover(of: ListingQuery(area: .region("old-town")), budget: 40) { code in
            code == "old-town" ? AreaCover(cells: cells) : nil
        }

        #expect(cover == AreaCover(cells: [cells[1], cells[3]]))
    }

    @Test("A circle is read as cells listings are filed in, made from its point's cell at the snapping length")
    func aCircleIsReadFromItsPointsCell() throws {
        let cell = try #require(Geohash(rawValue: "u281z"))
        let corner = try #require(Coordinate(latitude: cell.bounds.south + 0.001, longitude: cell.bounds.west + 0.001))
        func cover(around point: Coordinate) -> AreaCover {
            let query = ListingQuery(area: .around(point, radius: .kilometers(2)))
            return Self.standard.cover(of: query, budget: 40, snappingTo: 5)
        }

        // A point near the cell's corner is read as its centre is: the backend learns the cell, not the point.
        #expect(cover(around: corner) == cover(around: cell.center))
        #expect(cover(around: corner).cells.allSatisfy { (3...6).contains($0.length) })
        #expect(!cover(around: corner).isEverywhere)
    }
}
