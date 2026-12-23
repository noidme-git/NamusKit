import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// The Nostr adapter's endings and reads: deletions, moderators' labels, searches by area and page, photos, and what
/// it logs.
extension NostrListingServiceTests {
    // MARK: Endings and moderation

    @Test func aDeleteIsADeletionOfTheAddressSentToEveryRelay() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key).id
        let published = try #require(await relays.sentEvents(to: FakeRelays.app).last)

        try await service.delete(id, key: .sample("delete-1"))

        let deletion = try #require(await relays.sentEvents(to: FakeRelays.app).last)
        #expect(deletion.kind == .deletion)
        #expect(deletion.tags(named: "a").map(\.value) == [id.rawValue])
        #expect(deletion.tags(named: "e").map(\.value) == [published.id.hexEncodedString()])
        #expect(deletion.tags(named: "k").map(\.value) == ["30402"])
        #expect(await relays.sentEvents(to: FakeRelays.mirror).last?.id == deletion.id)
        await #expect(throws: ListingsError.notFound) {
            try await service.listing(id)
        }
    }

    @Test func theModeratorsNewestLabelIsTheListingsDecision() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key).id
        let removal = ModerationDecision(
            outcome: .removed,
            reasons: [.init(id: "prohibited", title: "Prohibited item")],
            decisionDate: Samples.now.addingTimeInterval(60)
        )
        let stranger = ModerationDecision(outcome: .reinstated, decisionDate: Samples.now.addingTimeInterval(120))
        await relays.store(
            try codec.label(removal, for: id, by: Samples.moderator.publicKey).signed(with: Samples.moderator),
            try codec.label(stranger, for: id, by: Samples.buyer.publicKey).signed(with: Samples.buyer)
        )

        let listing = try await service.listing(id)

        #expect(listing.state == .removed)
        #expect(listing.moderation?.outcome == .removed)
        #expect(listing.moderation?.reasons.map(\.id) == ["prohibited"])
        #expect(try await service.search(ListingQuery(), page: nil).listings.isEmpty)
        #expect(try await service.ownListings(page: nil).listings.map(\.state) == [.removed])
    }

    // MARK: Reading

    @Test func anAreaSearchAsksForTheCellsAroundIt() async throws {
        try await publish(by: Samples.seller)
        var far = Samples.content()
        far.locality = Listing.Locality(name: "Elsewhere", coordinate: Coordinate(latitude: 52.52, longitude: 13.40)!)
        try await publish(far, by: Samples.buyer)
        let query = ListingQuery(area: .around(Samples.square, radius: .kilometers(1)))

        let found = try await service().search(query, page: nil)

        #expect(found.listings.map(\.owner) == [Samples.sellerID])
        let filter = try #require(await relays.reads.first?.first)
        let cells = try #require(filter.tags["g"])
        #expect(cells.contains("u281z"))
        #expect(cells.allSatisfy { $0.count == 5 })
        #expect(cells.count <= 49)
        #expect(filter.kinds == [30402])
    }

    @Test func aSearchAsksForTheCategoryAndMatchesTheRestOnTheDevice() async throws {
        try await publish(by: Samples.seller)
        var dear = Samples.content()
        dear.title = "Mountain bicycle"
        dear.pricing = Listing.Pricing(amount: 900, currencyCode: "EUR")
        try await publish(dear, by: Samples.buyer)
        try await publish(by: Samples.moderator, state: .paused)

        let cheap = try await service().search(
            ListingQuery(text: "Bicycle", categoryID: Samples.vehicles, price: .init(upper: 500)), page: nil
        )
        let all = try await service().search(ListingQuery(categoryID: Samples.vehicles), page: nil)

        #expect(cheap.listings.map(\.owner) == [Samples.sellerID])
        #expect(Set(all.listings.map(\.owner)) == [Samples.sellerID, ListingEventCodec.person(Samples.buyer.publicKey)])
        #expect(await relays.reads.first?.first?.tags["t"] == ["vehicles"])
    }

    @Test func pagesSharingASecondLoseAndRepeatNothing() async throws {
        for key in [Samples.seller, Samples.buyer, Samples.moderator] {
            try await publish(by: key)
        }
        let service = service(pageSize: 2)

        let first = try await service.search(ListingQuery(), page: nil)
        let next = try #require(first.nextPage)
        let second = try await service.search(ListingQuery(), page: next)

        #expect(first.listings.count == 2)
        #expect(second.listings.count == 1)
        #expect(second.nextPage == nil)
        #expect(Set((first.listings + second.listings).map(\.id)).count == 3)
    }

    @Test func aPageMarkTheServiceDidntGiveIsNotFound() async throws {
        await #expect(throws: ListingsError.notFound) {
            try await service().search(ListingQuery(), page: "yesterday")
        }
    }

    @Test func aSearchByARegionIsUnsupported() async throws {
        await #expect(throws: ListingsError.unsupported) {
            try await service().search(ListingQuery(area: .region("north")), page: nil)
        }
    }

    // MARK: The log

    @Test func theLogShowsNoListingsWordsPlaceOrKeys() async throws {
        let sink = InMemoryLogSink()
        let log = Log(
            category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(0..<32)),
            now: { .distantPast }
        )
        let service = service(log: log)
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key).id
        await relays.answer(FakeRelays.app, .refused(RelayReason("blocked: Road bicycle")))
        _ = try? await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        let nearby = ListingQuery(text: "road", area: .around(Samples.square, radius: .kilometers(1)))
        _ = try await service.search(nearby, page: nil)
        _ = try? await service.search(ListingQuery(area: .region("north")), page: nil)

        let entries = sink.entries
        #expect(entries.count >= 4)
        let hidden = [
            "Road", "road", "Serviced", "Old Town", "u281", "48.137", "north", "write-1", "move-1",
            Samples.seller.publicKey.hexEncodedString(), "relay.example", "mirror.example"
        ]
        for entry in entries {
            #expect(entry.category == "listings.nostr")
            for text in hidden {
                #expect(!entry.message.contains(text), "\(entry.message)")
            }
        }
    }

    // MARK: Photos

    @Test func photosWithoutAPhotoHostAreUnsupported() async throws {
        let upload = Listing.Photo.Upload(id: .sample("photo-1"), data: Data("hello".utf8), contentType: "image/jpeg")
        await #expect(throws: ListingsError.unsupported) {
            try await service().upload(upload, key: Self.key)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service().deletePhoto(Listing.Photo(id: .sample("photo-1"), url: Samples.photoURL), key: Self.key)
        }
    }

    @Test func aPhotoIsKeptOnThePhotoHostUnderItsHash() async throws {
        let host = StubServer { request in
            switch (request.method, request.url.path) {
            case (.head, "/upload"), (.delete, _): .status(200)
            case (.put, "/upload"):
                .text(
                    #"{"sha256":"\#(Samples.blobHash)","size":5}"#, headers: ["Content-Type": "application/json"]
                )
            default: .status(404)
            }
        }
        let moment = moment
        let photos = BlossomClient(
            servers: [host.baseURL], route: host.makeRoute(), timeout: nil, clock: ImmediateClock(),
            now: { moment.now }
        )
        let service = service(photos: photos)
        let upload = Listing.Photo.Upload(id: .sample("photo-1"), data: Data("hello".utf8), contentType: "image/jpeg")

        let photo = try await service.upload(upload, key: Self.key)
        try await service.deletePhoto(photo, key: .sample("write-2"))

        #expect(photo == Listing.Photo(id: .sample("photo-1"), url: host.baseURL.appending(path: Samples.blobHash)))
        #expect(host.requests.map(\.method) == [.head, .put, .delete])
        await #expect(throws: ListingsError.notFound) {
            try await service.deletePhoto(Listing.Photo(id: .sample("photo-2"), url: Samples.photoURL), key: Self.key)
        }
    }
}
