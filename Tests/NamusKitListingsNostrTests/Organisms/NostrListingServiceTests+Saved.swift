import Foundation
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// Saved listings as the person's private bookmark list (NIP-51, kind 10003): listing addresses sealed to their own
/// key, on the app's relay alone, the newest list winning, what the kit doesn't own kept, and a list that doesn't open
/// never replaced.
extension NostrListingServiceTests {
    static let bicycle = Listing.ID.sample("30402:\(Samples.buyer.publicKey.hexEncodedString()):bike")
    static let lamp = Listing.ID.sample("30402:\(Samples.buyer.publicKey.hexEncodedString()):lamp")
    /// Bookmarks as a client that seals with NIP-04 writes them: base64 text, then its IV.
    static let sealedWithNIP04 = "c2VhbGVkIGVsc2V3aGVyZQ==?iv=MDEyMzQ1Njc4OWFiY2RlZg=="

    /// The bookmark lists the app's relay was sent, in order.
    func sentLists() async -> [Event] {
        await market.received(on: market.app, kinds: [.bookmarks])
    }

    /// The newest bookmark list the app's relay was sent, opened with the seller's key.
    func sentList() async throws -> (list: ListEvent, event: Event) {
        let event = try #require(await sentLists().last)
        return (try await ListEvent(opening: event, with: LocalSigner(Samples.seller)), event)
    }

    @Test func aSavedListingIsAPrivateItemOfTheBookmarkListOnTheAppsRelay() async throws {
        let service = market.service()

        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))

        let (list, event) = try await sentList()
        #expect(event.kind.rawValue == 10003)
        #expect(event.author == Samples.seller.publicKey)
        #expect(event.tags.isEmpty)
        #expect(!event.content.contains("bike"))
        #expect(list.privateItems.map(\.tag.fields) == [["a", Self.bicycle.rawValue, "", "1800000000"]])
        #expect(await market.mirror.receivedEvents.isEmpty)
        #expect(try await service.savedListings() == [SavedListing(listingID: Self.bicycle, savedDate: Samples.now)])
    }

    @Test func savingAgainKeepsTheDateAndUnsavingOneNotSavedChangesNothing() async throws {
        let service = market.service()
        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))
        market.advance(by: 3_600)

        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-2"))
        try await service.setSaved(false, for: Self.lamp, key: .sample("save-3"))

        #expect(await sentLists().count == 1)
        #expect(try await service.savedListings() == [SavedListing(listingID: Self.bicycle, savedDate: Samples.now)])
    }

    @Test func eachListIsDatedAfterTheOneItReplacesSoTheNewestWins() async throws {
        let service = market.service()

        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))
        try await service.setSaved(true, for: Self.lamp, key: .sample("save-2"))
        try await service.setSaved(false, for: Self.bicycle, key: .sample("save-3"))

        let dates = await sentLists().map(\.createdAt.timeIntervalSince1970)
        #expect(dates == [1_800_000_000, 1_800_000_001, 1_800_000_002])
        #expect(try await service.savedListings().map(\.listingID) == [Self.lamp])
    }

    @Test func twoSavesAtOnceKeepBoth() async throws {
        let service = market.service()

        async let first: Void = service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))
        async let second: Void = service.setSaved(true, for: Self.lamp, key: .sample("save-2"))
        _ = try await (first, second)

        #expect(Set(try await service.savedListings().map(\.listingID)) == [Self.bicycle, Self.lamp])
    }

    @Test func whatTheListHoldsBesideTheKitsListingsIsKept() async throws {
        let note = ListEvent.Item(Event.Tag("e", [String(repeating: "ab", count: 32)]))
        let article = ListEvent.Item(Event.Tag("a", ["30023:\(Samples.buyer.publicKey.hexEncodedString()):essay"]))
        let earlier = ListEvent(kind: .bookmarks, publicItems: [note], privateItems: [article, .topic("bikes")])
        let seller = LocalSigner(Samples.seller)
        let earlierEvent = try await earlier.unsigned(sealedBy: seller, createdAt: Samples.now.addingTimeInterval(-60))
            .signed(by: seller)
        try await market.keep(earlierEvent, on: market.app)
        let service = market.service()

        #expect(try await service.savedListings().isEmpty)
        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))

        let (list, _) = try await sentList()
        #expect(list.publicItems == [note])
        #expect(list.privateItems.map(\.tag.name) == ["a", "t", "a"])
        #expect(list.privateItems.first == article)
        #expect(try await service.savedListings().map(\.listingID) == [Self.bicycle])
    }

    @Test func anItemWithoutADateIsDatedByItsList() async throws {
        let listDate = Samples.now.addingTimeInterval(-60)
        let lamp = try #require(Event.Address(tagValue: Self.lamp.rawValue))
        let earlier = ListEvent(kind: .bookmarks, privateItems: [.address(lamp)])
        let seller = LocalSigner(Samples.seller)
        let earlierEvent = try await earlier.unsigned(sealedBy: seller, createdAt: listDate).signed(by: seller)
        try await market.keep(earlierEvent, on: market.app)

        #expect(try await market.service().savedListings() == [SavedListing(listingID: Self.lamp, savedDate: listDate)])
    }

    @Test(arguments: ["not sealed", sealedWithNIP04])
    func aListThatDoesntOpenAsTheKitsIsNeverReplaced(content: String) async throws {
        let theirs = try UnsignedEvent(
            author: Samples.seller.publicKey, kind: .bookmarks, content: content, createdAt: Samples.now
        ).signed(with: Samples.seller)
        try await market.keep(theirs, on: market.app)
        let service = market.service()

        await #expect(throws: ListingsError.malformed) {
            try await service.savedListings()
        }
        await #expect(throws: ListingsError.malformed) {
            try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))
        }
        #expect(await sentLists() == [theirs])
    }

    @Test func aSaveSentAgainSendsTheSameList() async throws {
        let service = market.service()
        await market.app.setPolicy { _ in RelayReason("error: storage failed") }
        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))
        }
        await market.app.setPolicy { _ in nil }
        market.advance(by: 60)

        try await service.setSaved(true, for: Self.bicycle, key: .sample("save-1"))

        let sent = await sentLists()
        #expect(sent.count == 2)
        #expect(sent[0].id == sent[1].id)
    }

    @Test func aRelayThatAnswersNothingIsNoNetwork() async throws {
        await market.app.setReachable(false)

        await #expect(throws: ListingsError.networkUnavailable) {
            try await market.service().savedListings()
        }
    }

    @Test func onlyAListingsAddressIsSaved() async throws {
        await #expect(throws: ListingsError.notFound) {
            try await market.service().setSaved(true, for: .sample("not-an-address"), key: .sample("save-1"))
        }
    }
}
