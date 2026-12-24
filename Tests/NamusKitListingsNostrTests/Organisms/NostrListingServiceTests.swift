import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitRealtime
import NamusKitTesting
import Testing

/// The Nostr adapter against relays in memory: one signed event per change, the relay's answers as the kit's, the
/// newest version winning, deletions, moderators' labels, reads by area and page, and offers and saved searches left
/// to the chat and the phone.
@Suite(.timeLimit(.minutes(1)))
struct NostrListingServiceTests {
    static let key = ListingWrite.ID.sample("write-1")

    let relays = FakeRelays()
    let store = InMemoryFileStore()
    let moment = Moment()
    let categories: CategoryTree

    init() throws {
        categories = try Samples.categories()
    }

    var codec: ListingEventCodec {
        ListingEventCodec(categories: categories)
    }

    func service(
        mirrors: Set<URL> = [FakeRelays.mirror],
        pageSize: Int = 50,
        photos: BlossomClient? = nil,
        signer: any NostrSigner = LocalSigner(Samples.seller),
        now: (@Sendable () -> Date)? = nil,
        log: Log = .disabled
    ) -> NostrListingService {
        let moment = moment
        return .testing(
            relays: relays, store: store, categories: categories, mirrors: mirrors, pageSize: pageSize,
            photos: photos, signer: signer, now: now ?? { moment.now }, log: log
        )
    }

    /// Keeps a listing on the app's relay, published by `key` with the change `write`, as another device would.
    @discardableResult
    func publish(
        _ content: ListingContent = Samples.content(),
        by key: PrivateKey = Samples.buyer,
        write: String = "write-1",
        state: Listing.State = .live,
        at date: Date = Samples.now
    ) async throws -> Listing {
        let listing = Listing(
            id: codec.listingID(for: .sample(write), by: key.publicKey),
            owner: ListingEventCodec.person(key.publicKey),
            categoryID: Samples.bicycles,
            content: content,
            state: state,
            postedDate: date,
            modificationDate: date,
            expirationDate: date.addingTimeInterval(30 * 86_400)
        )
        await relays.store(try codec.event(for: listing).signed(with: key))
        return try #require(codec.listing(from: try codec.event(for: listing).signed(with: key)))
    }

    // MARK: Once each

    @Test func aCreateIsOneSignedEventAtTheAddressItsKeyMakes() async throws {
        let listing = try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key)

        #expect(listing.id == Samples.listingID)
        #expect(listing.owner == Samples.sellerID)
        #expect(listing.state == .live)
        #expect(listing.revision == "1800000000")
        #expect(listing.expirationDate == Samples.now.addingTimeInterval(30 * 86_400))
        let sent = await relays.sentEvents(to: FakeRelays.app)
        #expect(sent.map(\.kind) == [30402])
        #expect(sent.first?.author == Samples.seller.publicKey)
        #expect(try await service().listing(Samples.listingID) == listing)
    }

    @Test func aChangeSentAgainAfterNoAnswerSendsTheSameEventAndADuplicateIsDone() async throws {
        let service = service()
        await relays.answer(FakeRelays.app, .timedOut)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key)
        }

        moment.advance(by: 60)
        await relays.answer(FakeRelays.app, .refused(RelayReason("duplicate: have it already")))
        let listing = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key)

        let sent = await relays.sentEvents(to: FakeRelays.app)
        #expect(sent.count == 2)
        #expect(sent[0].id == sent[1].id)
        #expect(listing.revision == "1800000000")
    }

    @Test func twoCallsWithOneKeyAtOnceSendOneEvent() async throws {
        let moment = moment
        let service = service(signer: MeetingSigner(), now: {
            moment.advance(by: 1)
            return moment.now
        })
        async let first = service.create(in: Samples.bicycles, Samples.content(), key: Self.key)
        async let second = service.create(in: Samples.bicycles, Samples.content(), key: Self.key)

        let listings = try await [first, second]

        #expect(Set(await relays.sentEvents(to: FakeRelays.app).map(\.id)).count == 1)
        #expect(listings[0] == listings[1])
    }

    @Test func aChangeTheRelayRefusedIsSignedAfreshWhenSentAgain() async throws {
        let service = service()
        await relays.answer(FakeRelays.app, .refused(RelayReason("invalid: bad tag")))
        await #expect(throws: ListingsError.notAllowed) {
            try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key)
        }

        moment.advance(by: 60)
        _ = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key)

        let sent = await relays.sentEvents(to: FakeRelays.app)
        #expect(sent.count == 2)
        #expect(sent[0].id != sent[1].id)
    }

    // MARK: The relay's answers

    static let answers: [(PublishOutcome, ListingsError)] = [
        (.refused(RelayReason("rate-limited: slow down")), .rateLimited(retryAfter: nil)),
        (.refused(RelayReason("auth-required: who are you")), .unauthorized),
        (.refused(RelayReason("restricted: members only")), .notAllowed),
        (.refused(RelayReason("blocked: not here")), .notAllowed),
        (.refused(RelayReason("pow: difficulty 20")), .notAllowed),
        (.refused(RelayReason("invalid: bad tag")), .notAllowed),
        (.refused(RelayReason("no reason given")), .notAllowed),
        (.refused(RelayReason("error: storage failed")), .serverUnavailable),
        (.timedOut, .serverUnavailable),
        (.failed(.timedOut), .networkUnavailable)
    ]

    @Test(arguments: answers)
    func theAppsRelaysRefusalIsTheKitsErrorAndNothingIsMirrored(
        answer: PublishOutcome,
        error: ListingsError
    ) async throws {
        await relays.answer(FakeRelays.app, answer)

        await #expect(throws: error) {
            try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key)
        }
        #expect(await relays.sentEvents(to: FakeRelays.mirror).isEmpty)
    }

    /// The pool sends no event the app's relay would refuse, as its published limits say: the change is refused as
    /// the relay's own refusal would be, and isn't copied anywhere.
    @Test func aChangeThePoolDidntSendToTheAppsRelayIsNotAllowedAndNothingIsMirrored() async throws {
        await relays.makeUnreachable(FakeRelays.app)

        await #expect(throws: ListingsError.notAllowed) {
            try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key)
        }
        #expect(await relays.sentEvents(to: FakeRelays.mirror).isEmpty)
    }

    @Test func aListingTheRelayHoldsIsInReviewAndIsntMirrored() async throws {
        await relays.answer(FakeRelays.app, .refused(RelayReason("restricted: held for review")))

        let listing = try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key)

        #expect(listing.state == .inReview)
        #expect(await relays.sentEvents(to: FakeRelays.mirror).isEmpty)
    }

    @Test func theRelaysThatTookAListingAreRecordedSoItsDeletionReachesThemAfterARelaunch() async throws {
        await relays.answer(FakeRelays.mirror, .refused(RelayReason("blocked: not here")))
        let id = try await service(mirrors: [FakeRelays.mirror, FakeRelays.secondMirror])
            .create(in: Samples.bicycles, Samples.content(), key: Self.key).id

        // The app drops both mirrors, and starts again with the same store.
        try await service(mirrors: []).delete(id, key: .sample("delete-1"))

        #expect(await relays.sentEvents(to: FakeRelays.secondMirror).map(\.kind) == [30402, .deletion])
        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.kind) == [30402])
        #expect(await relays.sentEvents(to: FakeRelays.app).map(\.kind) == [30402, .deletion])
    }

    @Test(arguments: [PublishOutcome.timedOut, .refused(RelayReason("duplicate: have it already"))])
    func aMirrorThatMayHoldTheListingIsRecordedSoItGetsTheDeletionOnceTheAppDropsIt(
        answer: PublishOutcome
    ) async throws {
        await relays.answer(FakeRelays.mirror, answer)
        let id = try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key).id

        try await service(mirrors: []).delete(id, key: .sample("delete-1"))

        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.kind) == [30402, .deletion])
    }

    @Test func aListingIsCopiedToTheMirrorsWhoseAnswerDoesntDecideIt() async throws {
        await relays.answer(FakeRelays.mirror, .refused(RelayReason("blocked: not here")))

        let listing = try await service().create(in: Samples.bicycles, Samples.content(), key: Self.key)

        #expect(listing.state == .live)
        let app = await relays.sentEvents(to: FakeRelays.app)
        #expect(await relays.sentEvents(to: FakeRelays.mirror).map(\.id) == app.map(\.id))
    }

    // MARK: The newest wins

    @Test func anEditIsDatedAfterTheVersionItChangesAndWins() async throws {
        let service = service()
        let created = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key)

        let edited = try await service.update(
            created.id, in: Samples.bicycles, to: Samples.content(details: "New tyres."),
            baseRevision: created.revision, key: .sample("write-2")
        )

        #expect(edited.revision == "1800000001")
        #expect(edited.postedDate == Samples.now)
        #expect(try await service.listing(created.id).content.details == "New tyres.")
        let later = try await service.update(
            created.id, in: Samples.bicycles, to: Samples.content(details: "Newer tyres."),
            baseRevision: "1800000100", key: .sample("write-3")
        )
        #expect(later.revision == "1800000101")
    }

    @Test func movesPublishTheStateTheyLeadTo() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key).id

        let paused = try await service.apply(.pause, to: id, closing: nil, key: .sample("move-1"))
        #expect(paused.state == .paused)
        await #expect(throws: ListingsError.notAllowed) {
            try await service.apply(.pause, to: id, closing: nil, key: .sample("move-2"))
        }
        let resumed = try await service.apply(.resume, to: id, closing: nil, key: .sample("move-3"))
        #expect(resumed.state == .live)
        let sold = Listing.Closing(outcome: .completed, closedDate: Samples.now)
        let closed = try await service.apply(.close, to: id, closing: sold, key: .sample("move-4"))
        #expect(closed.state == .closed)
        #expect(closed.closing?.outcome == .completed)
        let soldVersion = await relays.sentEvents(to: FakeRelays.app).last { $0.kind == 30402 }
        #expect(soldVersion?.tags(named: "status").first?.value == "sold")
    }

    @Test func aRenewedListingIsLiveForAnotherLifetime() async throws {
        let service = service()
        let id = try await service.create(in: Samples.bicycles, Samples.content(), key: Self.key).id
        moment.advance(by: 31 * 86_400)

        let renewed = try await service.apply(.renew, to: id, closing: nil, key: .sample("move-1"))

        #expect(renewed.state == .live)
        #expect(renewed.expirationDate == moment.now.addingTimeInterval(30 * 86_400))
    }

    @Test func onlyTheOwnerChangesAListing() async throws {
        let theirs = try await publish(by: Samples.buyer)
        let service = service()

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
        #expect(await relays.sentEvents(to: FakeRelays.app).isEmpty)
    }

    // MARK: Offers and saved searches

    @Test func offersAndSavedSearchesAreUnsupportedAndNothingOfThemReachesTheRelays() async throws {
        let service = service()
        let offer = ListingOffer.Step.make(
            .sample("offer-1"), listing: Samples.listingID, amount: 400, currencyCode: "EUR"
        )
        let search = SavedSearch(
            name: "Bicycles", query: ListingQuery(text: "bicycle"), alerts: .daily, creationDate: Samples.now
        )

        await #expect(throws: ListingsError.unsupported) { try await service.offers(page: nil) }
        await #expect(throws: ListingsError.unsupported) { try await service.send(offer, key: Self.key) }
        await #expect(throws: ListingsError.unsupported) { try await service.savedSearches() }
        await #expect(throws: ListingsError.unsupported) { try await service.save(search, key: Self.key) }
        await #expect(throws: ListingsError.unsupported) {
            try await service.markViewed(search.id, at: Samples.now, key: Self.key)
        }
        await #expect(throws: ListingsError.unsupported) { try await service.deleteSearch(search.id, key: Self.key) }
        #expect(await relays.sentEvents(to: FakeRelays.app).isEmpty)
        #expect(await relays.reads.isEmpty)
    }
}

/// The seller's key as a signer that holds the first signing until a second one comes, so two changes are signed at
/// once, each at its own moment.
actor MeetingSigner: NostrSigner {
    nonisolated var publicKey: PublicKey {
        Samples.seller.publicKey
    }

    private var first: CheckedContinuation<Void, Never>?
    private var arrivals = 0

    func sign(_ event: UnsignedEvent) async throws(SignerError) -> Event {
        arrivals += 1
        if arrivals == 1 {
            await withCheckedContinuation { first = $0 }
        } else {
            first?.resume()
            first = nil
        }
        return try await LocalSigner(Samples.seller).sign(event)
    }

    func seal(_ text: String, for publicKey: PublicKey) async throws(SignerError) -> String {
        try await LocalSigner(Samples.seller).seal(text, for: publicKey)
    }

    func open(_ payload: String, from publicKey: PublicKey) async throws(SignerError) -> String {
        try await LocalSigner(Samples.seller).open(payload, from: publicKey)
    }
}
