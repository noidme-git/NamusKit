import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitPlaces
import Testing

// MARK: - What the person wrote

/// Personal data the tests feed through every call: each piece names "zebra" or is a number no log line holds, so a
/// message that shows any of it is found.
enum Personal {
    static let title = "Zebra crossing bicycle"
    static let details = "Ring Zebra about the frame"
    static let caption = "Zebra stripes on the top tube"
    static let amount: Decimal = 1234.56
    static let queryText = "zebra commuter"
    static let searchName = "Zebra alerts"
    static let locality = "Zebraville"
    static let regionCode = "zebra-region"
    static let coordinate = Coordinate(latitude: 12.3456, longitude: 76.5432)
    static let photoURL = URL(string: "https://photos.example/zebra.jpg")
    /// Where an in-memory photo host keeps the photos it publishes, which no log line names.
    static let photoHost = "photos.invalid"
    static let reportDetails = "Zebra asked for a deposit first"

    /// The text no message may hold: the personal data above, and identifiers, which go only redacted.
    static let forbidden = [
        "zebra", "Zebra", "1234.56", "1234,56", "12.3456", "76.5432", photoHost,
        "seller-1", "buyer-1", "bike-1", "listing-1", "search-1", "offer-1"
    ]

    /// A bicycle's content with no problems, holding every piece of personal data a listing does.
    static var content: ListingContent {
        var content = BicycleSchema.valid
        content.title = title
        content.details = details
        content.pricing?.amount = amount
        content.photos = [Listing.Photo(id: .sample("photo-1"), url: photoURL, caption: caption)]
        content.locality = Listing.Locality(name: locality, regionCode: regionCode, coordinate: coordinate)
        return content
    }

    /// A search holding a name, query text and an area around a coordinate.
    static var search: SavedSearch {
        SavedSearch(
            id: .sample("search-1"),
            name: searchName,
            query: ListingQuery(
                text: queryText,
                categoryID: Samples.bicycles,
                area: coordinate.map { .around($0, radius: .kilometers(5)) }
            ),
            alerts: .daily,
            creationDate: Samples.now
        )
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
    }

    /// A centre fixture whose centre writes to the test's log.
    func makeFixture(
        account: PersonID = Samples.seller,
        listings: [Listing] = [],
        offers: [ListingOffer] = [],
        savedSearches: [SavedSearch] = [],
        policy: ListingCenter.Policy = .standard
    ) -> CenterFixture {
        CenterFixture(
            account: account,
            listings: listings,
            offers: offers,
            savedSearches: savedSearches,
            policy: policy,
            log: log
        )
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// personal data or an identifier in the clear.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            let category = entry.category
            #expect(LogCoverage.allCategories.contains(category), "\(category)", sourceLocation: sourceLocation)
            for text in Personal.forbidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
