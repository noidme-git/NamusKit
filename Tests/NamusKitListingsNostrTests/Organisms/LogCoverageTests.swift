import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitModerationNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// What the service and its parts log: each under its own category, its saved listings under "listings-nostr.saved"
/// and the operator's decisions under "listings-nostr.moderation", with changes and listings redacted, and never a
/// listing's words, its place or a key.
///
/// The tests drive the service over relays in memory, so they sit with the organisms. Listings and the relays'
/// reasons speak of a road bicycle in the Old Town; no message may show them.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let market: Marketplace
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    init() throws {
        market = try Marketplace()
    }

    /// The log every service is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func token(_ text: String) -> String {
        redactor.redact(text)
    }

    /// The entries under `category`, as the tests compare them.
    func written(under category: String) -> [Written] {
        sink.entries.filter { $0.category == category }.map(Written.init)
    }

    @Test func theServiceAndItsPartsEachWriteUnderTheirOwnCategory() async throws {
        let feed = OperatorFeed(
            pool: RelayPool(), operators: [Samples.moderator.publicKey], namespace: OperatorFixture.namespace,
            keys: .npub, store: InMemoryFileStore()
        )
        let service = market.service(moderation: .init(policy: OperatorFixture.policy, feed: feed), log: log)
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        _ = try await service.listing(id)
        try await service.setSaved(true, for: id, key: .sample("save-1"))
        market.advance(by: 60)
        try await service.delete(id, key: .sample("delete-1"))

        let categories = Set(sink.entries.map(\.category))
        #expect(categories.isSubset(of: [
            "listings.area", "places-nostr.posts", "nostr.transport", "listings-nostr.saved",
            "listings-nostr.moderation"
        ]))
        #expect(written(under: "listings-nostr.moderation") == [
            Written(
                .debug, "Read the operator's decisions on 0 of 1 listing(s)", category: "listings-nostr.moderation"
            )
        ])
        #expect(written(under: "listings-nostr.saved").last == Written(
            .info, "Saved the listing \(token(id.rawValue))", category: "listings-nostr.saved"
        ))
    }

    @Test func aSaveTheRelayRefusesIsLoggedWithItsCode() async throws {
        await market.app.setPolicy { _ in RelayReason("blocked: the seller's road bicycle") }

        _ = try? await market.service(log: log).setSaved(true, for: Samples.listingID, key: .sample("save-1"))

        #expect(written(under: "listings-nostr.saved") == [Written(
            .warning,
            "The relay didn't take the change \(token("save-1")): refused (blocked), ListingsError.notAllowed",
            category: "listings-nostr.saved"
        )])
    }

    @Test func theLogShowsNoListingsWordsPlaceOrKeys() async throws {
        let service = market.service(log: log)
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        await market.app.setPolicy { _ in RelayReason("blocked: Road bicycle in the Old Town") }
        _ = try? await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        _ = try? await service.setSaved(true, for: id, key: .sample("save-1"))
        await market.app.setPolicy { _ in nil }
        let nearby = ListingQuery(text: "road", area: .around(Samples.square, radius: .kilometers(1)))
        _ = try await service.search(nearby, page: nil)
        _ = try await service.listing(id)

        let entries = sink.entries
        #expect(entries.count >= 4)
        let hidden = [
            "Road", "road", "Serviced", "Old Town", "u281", "48.137", "write-1", "move-1", "save-1", Samples.postKey,
            Samples.seller.publicKey.hexEncodedString(), Samples.sellerID.rawValue
        ]
        for entry in entries {
            for text in hidden {
                #expect(!entry.message.contains(text), "\(entry.category): \(entry.message)")
            }
        }
    }

    @Test func savedListingsSealedInAFormTheKitCantOpenAreLoggedAsLeftAsTheyAre() async throws {
        let theirs = try UnsignedEvent(
            author: Samples.seller.publicKey, kind: .bookmarks,
            content: NostrListingServiceTests.sealedWithNIP04, createdAt: Samples.now
        ).signed(with: Samples.seller)
        try await market.keep(theirs, on: market.app)

        _ = try? await market.service(log: log).savedListings()

        #expect(written(under: "listings-nostr.saved") == [Written(
            .error,
            "The saved listings are sealed in a form this kit can't open, so they're left as they are",
            category: "listings-nostr.saved"
        )])
    }

    /// An entry as the tests compare it: its level, category and message.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ message: String, category: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.message, category: entry.category)
        }

        var description: String {
            "\(level) \(category): \(message)"
        }
    }
}
