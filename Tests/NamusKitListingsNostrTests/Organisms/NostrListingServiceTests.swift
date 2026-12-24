import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitTesting
import Testing

/// The service composed from the generic parts, against relays in memory: a listing at the address its change makes,
/// owned by its author's `npub`, once for each change; the app's relay's answer deciding each change, mirrors copied
/// once it has the listing; edits and moves; only the owner's changes; and offers and saved searches left to the chat
/// and the device.
@Suite(.timeLimit(.minutes(1)))
struct NostrListingServiceTests {
    let market: Marketplace

    init() throws {
        market = try Marketplace()
    }

    /// The listing events the relay was sent, in order.
    func listingEvents(on relay: InMemoryRelay) async -> [Event] {
        await market.received(on: relay, kinds: [.listing])
    }

    // MARK: Once each, at its address

    @Test func aListingIsNamedByItsAddressAndOwnedByItsAuthorsNpub() async throws {
        let listing = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        let sent = await listingEvents(on: market.app)
        let event = try #require(sent.first)
        #expect(sent.count == 1)
        #expect(listing.id == Samples.listingID)
        #expect(listing.id.rawValue.utf8.count == 97)
        #expect(event.address?.tagValue == listing.id.rawValue)
        #expect(event.identifier == Samples.postKey)
        #expect(event.author == Samples.seller.publicKey)
        #expect(listing.owner == Samples.sellerID)
        #expect(listing.state == .live)
        #expect(listing.revision == event.id.hexEncodedString())
        #expect(listing.expirationDate == Samples.now.addingTimeInterval(30 * 86_400))
        let read = try await market.service().listing(listing.id)
        #expect(read.id == listing.id)
        #expect(read.owner == Samples.sellerID)
        #expect(read.revision == listing.revision)
    }

    @Test func aChangeSentAgainAfterTheRelayFailedSendsTheSameEvent() async throws {
        let service = market.service()
        await market.app.setPolicy { _ in RelayReason("error: storage failed") }
        await #expect(throws: ListingsError.networkUnavailable) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        }

        await market.app.setPolicy { _ in nil }
        market.advance(by: 60)
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        let sent = await listingEvents(on: market.app)
        #expect(sent.count == 2)
        #expect(sent[0].id == sent[1].id)
        #expect(listing.revision == sent[0].id.hexEncodedString())
    }

    @Test func twoCallsWithOneKeyAtOnceSendOneEvent() async throws {
        let service = market.service()

        async let first = service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        async let second = service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let listings = try await [first, second]

        #expect(await listingEvents(on: market.app).count == 1)
        #expect(listings[0] == listings[1])
    }

    // MARK: The app's relay decides, the mirrors copy

    @Test func aListingIsCopiedToTheMirrorsWhoseAnswerDoesntDecideIt() async throws {
        await market.mirror.setPolicy { _ in RelayReason("blocked: not here") }

        let listing = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        #expect(listing.state == .live)
        let app = await listingEvents(on: market.app)
        #expect(await listingEvents(on: market.mirror).map(\.id) == app.map(\.id))
    }

    @Test func theAppsRelaysRefusalIsTheKitsErrorAndNothingIsMirrored() async throws {
        await market.app.setPolicy { _ in RelayReason("blocked: not here") }

        await #expect(throws: ListingsError.notAllowed) {
            try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        }
        #expect(await market.mirror.receivedEvents.isEmpty)
    }

    @Test func aListingTheRelayHoldsIsInReviewAndIsntMirrored() async throws {
        await market.app.setPolicy { _ in RelayReason("restricted: held for review [hold.new-key]") }

        let listing = try await market.service().create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        #expect(listing.state == .inReview)
        #expect(await market.mirror.receivedEvents.isEmpty)
    }

    // MARK: Refused on the phone

    @Test func detailsTooLongForTheRelayAreAProblemWithTheDetailsAndNothingIsSent() async throws {
        var content = Samples.content(details: String(repeating: "a", count: 32_000))
        content.photos = []
        let tooLong = ListingsError.invalid([ListingProblem(.details, .rejected(code: "invalid", message: nil))])

        await #expect(throws: tooLong) {
            try await market.service().create(in: Samples.bicycles, content, key: Samples.write)
        }
        #expect(await market.app.receivedEvents.isEmpty)
    }

    // MARK: Edits and moves

    @Test func anEditIsANewVersionAtTheSameAddress() async throws {
        let service = market.service()
        let created = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        market.advance(by: 1)

        let edited = try await service.update(
            created.id, in: Samples.bicycles, to: Samples.content(details: "New tyres."),
            baseRevision: created.revision, key: .sample("write-2")
        )

        #expect(edited.id == created.id)
        #expect(edited.revision != created.revision)
        #expect(edited.postedDate == Samples.now)
        #expect(try await service.listing(created.id).content.details == "New tyres.")
        #expect(await market.app.storedEvents.filter { $0.kind == .listing }.count == 1)
    }

    @Test func anEditInTheSecondOfTheVersionItChangesIsDatedAfterItAndWins() async throws {
        let service = market.service()
        let created = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)

        await withKnownIssue("""
            NostrAreaPostService dates each version at now(), so an edit in the same second has the same created_at \
            as the version it replaces, and relays keep the lower event ID (NIP-01)
            """) {
            _ = try await service.update(
                created.id, in: Samples.bicycles, to: Samples.content(details: "New tyres."),
                baseRevision: created.revision, key: .sample("write-2")
            )
            let versions = await listingEvents(on: market.app)
            #expect(versions.count == 2)
            #expect(versions.last?.createdAt ?? .distantPast > created.modificationDate)
            #expect(try await service.listing(created.id).content.details == "New tyres.")
        }
    }

    @Test func movesPublishTheStateTheyLeadTo() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        market.advance(by: 1)

        let paused = try await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        #expect(paused.state == .paused)
        market.advance(by: 1)
        let resumed = try await service.apply(.resume, to: id, closing: nil, key: .sample("move-2"))
        #expect(resumed.state == .live)
        market.advance(by: 1)
        let sold = Listing.Closing(outcome: .completed, closedDate: market.clock.date)
        let closed = try await service.apply(.close, to: id, closing: sold, key: .sample("move-3"))

        #expect(closed.state == .closed)
        #expect(closed.closing?.outcome == .completed)
        let soldVersion = await listingEvents(on: market.app).last
        #expect(soldVersion?.tags(named: "status").first?.value == "sold")
    }

    @Test func onlyTheOwnerChangesAListing() async throws {
        let theirs = try await market.service(signer: LocalSigner(Samples.buyer))
            .create(in: Samples.bicycles, Samples.content(), key: .sample("their-write"))
        let service = market.service()
        let before = await market.app.receivedEvents.count

        await #expect(throws: ListingsError.notAllowed) {
            try await service.update(
                theirs.id, in: Samples.bicycles, to: Samples.content(), baseRevision: nil, key: .sample("write-2")
            )
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await service.apply(.pause, to: theirs.id, closing: nil, key: .sample("move-1"))
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await service.delete(theirs.id, key: .sample("delete-1"))
        }
        #expect(await market.app.receivedEvents.count == before)
    }

    // MARK: Offers and saved searches

    @Test func offersAndSavedSearchesAreUnsupportedAndNothingOfThemReachesTheRelays() async throws {
        let service = market.service()
        let offer = ListingOffer.Step.make(
            .sample("offer-1"), listing: Samples.listingID, amount: 400, currencyCode: "EUR"
        )
        let search = SavedSearch(
            name: "Bicycles", query: ListingQuery(text: "bicycle"), alerts: .daily, creationDate: Samples.now
        )

        await #expect(throws: ListingsError.unsupported) { try await service.offers(page: nil) }
        await #expect(throws: ListingsError.unsupported) { try await service.send(offer, key: Samples.write) }
        await #expect(throws: ListingsError.unsupported) { try await service.savedSearches() }
        await #expect(throws: ListingsError.unsupported) { try await service.save(search, key: Samples.write) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.markViewed(search.id, at: Samples.now, key: Samples.write)
        }
        await #expect(throws: ListingsError.unsupported) {
            try await service.deleteSearch(search.id, key: Samples.write)
        }
        #expect(await market.app.receivedEvents.isEmpty)
    }

    // MARK: The app's centre

    @Test func aCentreMadeWithTheServicesOwnerEditsTheListingsTheServicePosts() async throws {
        let service = market.service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write).id
        let clock = market.clock
        let center = ListingCenter(
            service: service, account: service.owner, store: market.store, clock: clock, now: { clock.date }
        )

        let draft = try await center.makeDraft(editing: id)

        #expect(service.owner == Samples.sellerID)
        #expect(draft.listingID == id)
    }

    // MARK: People, as the app knows them

    @Test func theAppsMappingOfKeysToPeopleNamesTheOwnerAndTheListingsAndFindsThePersonsOwn() async throws {
        let accounts: [PublicKey: PersonID] = [
            Samples.seller.publicKey: .sample("seller-account"),
            Samples.buyer.publicKey: .sample("buyer-account")
        ]
        let people = PersonKeys(
            key: { person in accounts.first { $0.value == person }?.key },
            person: { key in accounts[key] }
        )
        let service = market.service(people: people)
        let mine = try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write)
        let theirs = try await market.service(signer: LocalSigner(Samples.buyer), people: people)
            .create(in: Samples.bicycles, Samples.content(), key: .sample("their-write"))

        let own = try await service.ownListings(page: nil)

        #expect(service.owner == .sample("seller-account"))
        #expect(mine.owner == .sample("seller-account"))
        #expect(theirs.owner == .sample("buyer-account"))
        #expect(try await service.listing(mine.id).owner == .sample("seller-account"))
        #expect(own.listings.map(\.id) == [mine.id])
        #expect(own.listings.map(\.owner) == [.sample("seller-account")])
    }

    #if os(macOS)
    @Test func aMappingThatKnowsNoOneByTheSignersKeyStopsTheProcess() async {
        await #expect(processExitsWith: .failure) {
            _ = NostrListingService(
                pool: RelayPool(),
                signer: LocalSigner(Samples.seller),
                people: PersonKeys(key: { _ in nil }, person: { _ in nil }),
                codec: ListingEventCodec(categories: try Samples.categories()),
                configuration: .init(relay: Marketplace.appURL, indexing: Marketplace.indexing),
                store: InMemoryFileStore()
            )
        }
    }
    #endif

    // MARK: The data wipe

    @Test func theServiceAddsTheStepsThatRemoveItsListingsAndWhereEachWent() {
        var registry = Registry()

        market.service().register(into: &registry)

        #expect(Set(registry.entries(of: DataWipe.Step.self).map(\.id)) == [
            "listings.area:area-listings",
            "relay-pool-transport:listing-posts/sending",
            "area-post-service:listing-posts/relays"
        ])
    }
}
