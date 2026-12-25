import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import Testing

/// A listing as a classified listing's event (NIP-99, kind 30402 by default): the tags it's written with, checked
/// against the forms NIP-99, NIP-40 and NIP-32 spell, what reads back, and what's refused before it's signed.
struct ListingEventCodecTests {
    let codec: ListingEventCodec

    init() throws {
        codec = ListingEventCodec(categories: try Samples.categories())
    }

    func signed(_ event: UnsignedEvent, by key: PrivateKey = Samples.seller) throws -> Event {
        try event.signed(with: key)
    }

    /// The sample content with its place named only, so it reads back as it was: a place's coordinate reads back as
    /// the centre of its smallest cell.
    static func namedPlaceContent() -> ListingContent {
        var content = Samples.content()
        content.locality = Listing.Locality(name: "Old Town")
        return content
    }

    // MARK: Writing

    @Test func aListingIsWrittenAsAClassifiedListing() throws {
        let event = try codec.event(for: Samples.listing())

        #expect(event.kind.rawValue == 30402)
        #expect(event.author == Samples.seller.publicKey)
        #expect(event.createdAt == Samples.now)
        #expect(event.content == "Serviced last spring.")
        #expect(event.tags.map(\.fields) == [
            ["d", "write-1"],
            ["title", "Road bicycle"],
            ["published_at", "1800000000"],
            ["status", "active"],
            ["price", "450", "EUR"],
            ["t", "vehicles"],
            ["t", "bicycles"],
            ["location", "Old Town"],
            ["g", "u28"],
            ["g", "u281"],
            ["g", "u281z"],
            ["image", Samples.photoURL.absoluteString],
            ["imeta", "url \(Samples.photoURL.absoluteString)", "id photo-1", "alt The bicycle from the side"],
            ["spec", "frame-size", "56"],
            ["L", "listing"],
            ["l", "negotiable", "listing"],
            ["expiration", "1802592000"]
        ])
    }

    @Test func aWrittenListingReadsBackAsItWas() throws {
        var content = Samples.content()
        content.locality = Listing.Locality(name: "Old Town")
        content.attributes = [
            Samples.model: .text("Sprint 3"),
            Samples.frameSize: .number(56.5),
            Samples.deposit: .money(50, currencyCode: "EUR"),
            Samples.colours: .choice(["red", "blue"]),
            Samples.serviced: .flag(true),
            Samples.availableFrom: .date(DateComponents(year: 2027, month: 2, day: 1))
        ]
        let listing = Samples.listing(content: content)

        let read = try #require(codec.listing(from: signed(codec.event(for: listing))))

        #expect(read == listing)
    }

    @Test func theListingsIdentifierIsItsAddress() throws {
        let key = ListingWrite.ID.sample("write-1")
        let id = codec.listingID(for: key, by: Samples.seller.publicKey)

        #expect(id == Samples.listingID)
        let address = Event.Address(kind: 30402, author: Samples.seller.publicKey, identifier: "write-1")
        #expect(codec.address(of: id) == address)
        #expect(codec.address(of: .sample("30403:\(Samples.seller.publicKey.hexEncodedString()):write-1")) == nil)
        #expect(codec.address(of: .sample("write-1")) == nil)
    }

    @Test func aChangeKeyTooLongForAnAddressGivesAShorterIdentifierEveryTime() throws {
        let key = ListingWrite.ID.sample(String(repeating: "k", count: 100))
        let id = codec.listingID(for: key, by: Samples.seller.publicKey)

        #expect(id.rawValue.utf8.count <= 128)
        #expect(id == codec.listingID(for: key, by: Samples.seller.publicKey))
        #expect(id != codec.listingID(for: .sample(String(repeating: "k", count: 99)), by: Samples.seller.publicKey))
    }

    @Test(arguments: [
        (Listing.State.paused, nil, "paused"),
        (.closed, Listing.Closing(outcome: .completed, closedDate: Samples.now), "sold"),
        (.closed, Listing.Closing(outcome: .withdrawn, closedDate: Samples.now), "closed")
    ])
    func aListingsStateIsItsStatus(state: Listing.State, closing: Listing.Closing?, status: String) throws {
        let listing = Samples.listing(content: Self.namedPlaceContent(), state: state, closing: closing)
        let event = try codec.event(for: listing)

        #expect(event.tags(named: "status").map(\.fields) == [["status", status]])
        #expect(try codec.listing(from: signed(event)) == listing)
    }

    @Test(arguments: [Listing.State.draft, .inReview, .expired, .rejected, .removed])
    func onlyLivePausedAndClosedListingsAreWritten(state: Listing.State) {
        #expect(throws: ListingsError.notAllowed) { try codec.event(for: Samples.listing(state: state)) }
    }

    @Test func aPriceCarriesItsPeriodAndUpperAmount() throws {
        var content = Samples.content()
        content.pricing = Listing.Pricing(amount: 12.5, upperAmount: 15, currencyCode: "EUR", period: .hour)
        let listing = Samples.listing(content: content)
        let event = try codec.event(for: listing)

        #expect(event.tags(named: "price").map(\.fields) == [["price", "12.5", "EUR", "hour"]])
        #expect(event.tags(named: "price_max").map(\.fields) == [["price_max", "15"]])
        #expect(event.tags(named: "l").isEmpty)
        #expect(try codec.listing(from: signed(event))?.content.pricing == content.pricing)
    }

    @Test func attributesAreWrittenAsSpecsAndReadByTheSchema() throws {
        var content = Samples.content()
        content.attributes = [
            Samples.colours: .choice(["red", "blue"]),
            Samples.deposit: .money(50, currencyCode: "EUR"),
            Samples.serviced: .flag(false),
            Samples.availableFrom: .date(DateComponents(year: 2027, month: 2, day: 1))
        ]
        let event = try codec.event(for: Samples.listing(content: content))

        #expect(event.tags(named: "spec").map(\.fields) == [
            ["spec", "available-from", "2027-02-01"],
            ["spec", "colours", "blue"],
            ["spec", "colours", "red"],
            ["spec", "deposit", "50", "EUR"],
            ["spec", "serviced", "false"]
        ])
    }

    @Test func specsTheSchemaDoesntKnowOrCantReadAreLeftOut() throws {
        let event = UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: 30402,
            tags: [
                .identifier("other-client"), Event.Tag("title", ["A bicycle"]), Event.Tag("t", ["bicycles"]),
                Event.Tag("spec", ["frame-size", "large"]),
                Event.Tag("spec", ["serviced", "true"]),
                Event.Tag("spec", ["wheels", "2"]),
                Event.Tag("spec", ["available-from", "2027-13-01"])
            ],
            createdAt: Samples.now
        )

        #expect(try codec.listing(from: signed(event))?.content.attributes == [Samples.serviced: .flag(true)])
    }

    @Test func photosMustBeUploadedFirst() {
        var content = Samples.content()
        content.photos.append(Listing.Photo(id: .sample("photo-2")))
        #expect(throws: ListingsError.invalid([ListingProblem(.photos, .missing)])) {
            try codec.event(for: Samples.listing(content: content))
        }
    }

    @Test func aListingTooLargeForTheEventIsRefused() {
        let content = Samples.content(details: String(repeating: "a", count: 40_000))
        #expect(throws: ListingsError.limitReached) { try codec.event(for: Samples.listing(content: content)) }
    }

    @Test func aListingOfAnotherOwnerThanItsAddressIsRefused() {
        var listing = Samples.listing()
        listing.owner = .sample(Samples.buyer.publicKey.hexEncodedString())
        #expect(throws: ListingsError.notAllowed) { try codec.event(for: listing) }
    }

    @Test func aListingInACategoryTheCatalogueDoesntHaveIsRefused() {
        var listing = Samples.listing()
        listing.categoryID = .sample("boats")
        #expect(throws: ListingsError.invalid([ListingProblem(.category, .notAnOption)])) {
            try codec.event(for: listing)
        }
    }

    // MARK: Reading

    @Test func anotherClientsListingReads() throws {
        let event = UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: 30402,
            tags: [
                .identifier("lh2j8ha"), Event.Tag("title", ["A bicycle"]), Event.Tag("price", ["300", "EUR"]),
                Event.Tag("status", ["sold"]), Event.Tag("t", ["vehicles"]), Event.Tag("t", ["bicycles"]),
                Event.Tag("t", ["used"]), Event.Tag("image", ["https://media.example.com/a.jpg", "800x600"]),
                Event.Tag("image", ["http://tracker.example.com/b.jpg"]), Event.Tag("g", ["u281z"])
            ],
            content: "Good as new.",
            createdAt: Samples.now
        )

        let listing = try #require(codec.listing(from: signed(event)))

        #expect(listing.id == .sample("30402:\(Samples.seller.publicKey.hexEncodedString()):lh2j8ha"))
        #expect(listing.owner == Samples.sellerID)
        #expect(listing.categoryID == Samples.bicycles)
        #expect(listing.state == .closed)
        #expect(listing.closing == Listing.Closing(outcome: .completed, closedDate: Samples.now))
        #expect(listing.postedDate == Samples.now)
        #expect(listing.expirationDate == nil)
        #expect(listing.content.title == "A bicycle")
        #expect(listing.content.details == "Good as new.")
        #expect(listing.content.pricing == Listing.Pricing(amount: 300, currencyCode: "EUR"))
        #expect(listing.content.photos.map(\.url) == [URL(string: "https://media.example.com/a.jpg")])
        #expect(listing.content.locality?.coordinate == Geohash(rawValue: "u281z")?.center)
    }

    @Test func anEventInNoCategoryTheCatalogueKnowsIsntRead() throws {
        let event = UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: 30402,
            tags: [.identifier("x"), Event.Tag("title", ["A boat"]), Event.Tag("t", ["boats"])],
            createdAt: Samples.now
        )
        #expect(try codec.listing(from: signed(event)) == nil)
    }

    @Test func anEventOfAnotherKindIsntAListing() throws {
        let event = UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: 30403,
            tags: [.identifier("x"), Event.Tag("title", ["A bicycle"]), Event.Tag("t", ["bicycles"])],
            createdAt: Samples.now
        )
        #expect(try codec.listing(from: signed(event)) == nil)
    }

    @Test func theKindIsTheAppsChoice() throws {
        let codec = ListingEventCodec(format: ListingEventFormat(kind: 30999), categories: try Samples.categories())
        let id = codec.listingID(for: .sample("write-1"), by: Samples.seller.publicKey)
        var listing = Samples.listing(content: Self.namedPlaceContent())
        listing.id = id

        let event = try codec.event(for: listing)

        #expect(event.kind.rawValue == 30999)
        #expect(try codec.listing(from: signed(event)) == listing)
        #expect(try ListingEventCodec(categories: Samples.categories()).listing(from: signed(event)) == nil)
    }

    // MARK: Moderation labels

    @Test func aModeratorsLabelIsWrittenAsANIP32Label() throws {
        let decision = ModerationDecision(
            outcome: .removed,
            reasons: [.init(id: "prohibited-item", title: "Prohibited item", details: "Weapons aren't allowed.")],
            decisionDate: Samples.now
        )

        let label = try codec.label(decision, for: Samples.listingID, by: Samples.moderator.publicKey)

        #expect(label.kind.rawValue == 1985)
        #expect(label.author == Samples.moderator.publicKey)
        #expect(label.createdAt == Samples.now)
        #expect(label.tags.map(\.fields) == [
            ["L", "moderation"],
            ["l", "removed", "moderation"],
            ["a", Samples.listingID.rawValue],
            ["reason", "prohibited-item", "Prohibited item", "Weapons aren't allowed."]
        ])
        let read = try #require(codec.decision(from: signed(label, by: Samples.moderator)))
        #expect(read.listingID == Samples.listingID)
        #expect(read.decision == decision)
    }

    @Test func aLabelInAnotherNamespaceOrOfAnotherOutcomeIsntADecision() throws {
        let listing = Samples.listingID.rawValue
        let tags: [[Event.Tag]] = [
            [Event.Tag("L", ["other"]), Event.Tag("l", ["removed", "other"]), Event.Tag("a", [listing])],
            [Event.Tag("L", ["moderation"]), Event.Tag("l", ["liked", "moderation"]), Event.Tag("a", [listing])],
            [Event.Tag("L", ["moderation"]), Event.Tag("l", ["removed", "moderation"])]
        ]
        for tags in tags {
            let label = UnsignedEvent(
                author: Samples.moderator.publicKey, kind: 1985, tags: tags, createdAt: Samples.now
            )
            #expect(try codec.decision(from: signed(label, by: Samples.moderator)) == nil)
        }
    }
}
