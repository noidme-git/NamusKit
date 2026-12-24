import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// What the in-memory service finds, and what a saved search alerts, agree with the one matcher on its table: each
/// finds a row's listing exactly when the row says the query matches it.
@Suite(.timeLimit(.minutes(1)))
struct MatcherAgreementTests {
    typealias Table = ListingQueryMatchingTests

    /// A service in the table's currency, for ``Samples/buyer``, holding the row's listing, and `savedSearches`.
    static func service(holding listing: Listing, savedSearches: [SavedSearch] = [],
                        now: @escaping @Sendable () -> Date) -> InMemoryListingService {
        InMemoryListingService(
            account: Samples.buyer,
            categories: Table.categories,
            currencyCode: Table.currencyCode,
            listings: [listing],
            savedSearches: savedSearches,
            now: now
        )
    }

    @Test("The in-memory service finds a listing exactly when the query matches it", arguments: Table.table)
    func inMemorySearch(_ row: Table.Row) async throws {
        let service = Self.service(holding: row.listing, now: { Samples.hour(2) })
        let found = try await service.search(row.query, page: nil).listings
        #expect(found.map(\.id) == (row.matches ? [row.listing.id] : []))
    }

    @Test("Given no currency, the in-memory service finds no listing by price, and any listing otherwise")
    func noCurrency() async throws {
        let service = InMemoryListingService(account: Samples.buyer, listings: [Table.listing()], now: { Samples.now })
        #expect(try await service.search(ListingQuery(price: .init(upper: 500)), page: nil).listings.isEmpty)
        #expect(try await service.search(ListingQuery(text: "road"), page: nil).listings.count == 1)
    }

    @Test("A saved search alerts a new listing exactly when its query matches it", arguments: Table.table)
    func savedSearchAlerts(_ row: Table.Row) async throws {
        let clock = ManualClock(startDate: Samples.hour(2))
        let search = SavedSearch(
            id: .sample("search-1"), name: "Search", query: row.query, alerts: .asTheyCome, creationDate: Samples.now
        )
        let center = ListingCenter(
            service: Self.service(holding: row.listing, savedSearches: [search], now: { clock.date }),
            account: Samples.buyer,
            store: InMemoryFileStore(),
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: .gmt,
            clock: clock,
            now: { clock.date }
        )
        try await center.start()
        await center.refresh()
        var alerted: [Listing.ID] = []
        for await alert in await center.checkSavedSearches() {
            alerted += alert.listings.map(\.id)
        }
        #expect(alerted == (row.matches ? [row.listing.id] : []))
    }
}
