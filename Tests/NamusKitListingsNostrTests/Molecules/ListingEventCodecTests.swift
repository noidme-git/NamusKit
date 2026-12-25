import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitModeration
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// A listing's own part of a classified listing's event (NIP-99, kind 30402 by default): the tags it's written with,
/// checked against the forms NIP-99 and NIP-40 spell, what reads back, other clients' listings, and the moderators'
/// labels (NIP-32).
struct ListingEventCodecTests {
    let codec: ListingEventCodec

    init() throws {
        codec = ListingEventCodec(categories: try Samples.categories())
    }

    /// The event of `listing` with the tags the area's mapping adds: its key, its cells in the town square from length
    /// 3 to 5, its category's path and its expiry, signed by `key`.
    func event(
        of listing: Listing,
        kind: Event.Kind = .classifiedListing,
        by key: PrivateKey = Samples.seller
    ) throws -> Event {
        let (content, tags) = try codec.encode(listing)
        let area = [
            Event.Tag.identifier(Samples.postKey), Event.Tag("g", ["u28"]), Event.Tag("g", ["u281"]),
            Event.Tag("g", ["u281z"]), Event.Tag("t", ["vehicles"]), Event.Tag("t", ["bicycles"])
        ]
        return try UnsignedEvent(
            author: key.publicKey, kind: kind, tags: area + tags, content: content, createdAt: Samples.now
        ).signed(with: key)
    }

    /// The sample content placed at the middle of its finest cell, as it reads back.
    static func placedContent() -> ListingContent {
        var content = Samples.content()
        content.locality = Listing.Locality(name: "Old Town", coordinate: Geohash(rawValue: "u281z")?.center)
        return content
    }

    /// `listing` as the codec reads it back: with no expiry, which the area's mapping reads from the event.
    static func readBack(_ listing: Listing) -> Listing {
        var listing = listing
        listing.expirationDate = nil
        return listing
    }

    // MARK: Writing

    @Test func aListingIsWrittenAsAClassifiedListing() throws {
        let (content, tags) = try codec.encode(Samples.listing())

        #expect(content == "Serviced last spring.")
        #expect(tags.map(\.fields) == [
            ["title", "Road bicycle"],
            ["published_at", "1800000000"],
            ["status", "active"],
            ["price", "450", "EUR"],
            ["negotiable", "true"],
            ["location", "Old Town"],
            ["image", Samples.photoURL.absoluteString],
            ["imeta", "url \(Samples.photoURL.absoluteString)", "id photo-1", "alt The bicycle from the side"],
            ["spec", "frame-size", "56"]
        ])
    }

    @Test func aWrittenListingReadsBackAsItWas() throws {
        let listing = Samples.listing(content: Self.placedContent())
        let event = try event(of: listing)

        #expect(codec.decode(event) == Self.readBack(listing))
    }

    @Test(arguments: [
        (Listing.State.live, nil, "active"),
        (.closed, Listing.Closing(outcome: .completed, closedDate: Samples.now), "sold")
    ])
    func aListingsStateIsItsStatus(state: Listing.State, closing: Listing.Closing?, status: String) throws {
        let listing = Samples.listing(content: Self.placedContent(), state: state, closing: closing)
        let event = try event(of: listing)

        #expect(event.tags(named: "status").map(\.fields) == [["status", status]])
        #expect(codec.decode(event) == Self.readBack(listing))
    }

    /// A listing paused or closed without a deal is withdrawn rather than posted, and one in any other state is
    /// never its owner's to post.
    @Test(arguments: [
        (Listing.State.paused, nil),
        (.closed, Listing.Closing(outcome: .withdrawn, closedDate: Samples.now)),
        (.draft, nil), (.inReview, nil), (.expired, nil), (.rejected, nil), (.removed, nil)
    ] as [(Listing.State, Listing.Closing?)])
    func onlyLiveAndSoldListingsArePosted(state: Listing.State, closing: Listing.Closing?) {
        #expect(throws: AreaPostError.unsupported) {
            try codec.encode(Samples.listing(state: state, closing: closing))
        }
    }

    @Test func aPriceCarriesItsPeriodAndUpperAmount() throws {
        var content = Self.placedContent()
        content.pricing = Listing.Pricing(amount: 12.5, upperAmount: 15, currencyCode: "EUR", period: .hour)
        let event = try event(of: Samples.listing(content: content))

        #expect(event.tags(named: "price").map(\.fields) == [["price", "12.5", "EUR", "hour"]])
        #expect(event.tags(named: "price_max").map(\.fields) == [["price_max", "15"]])
        #expect(event.tags(named: "negotiable").isEmpty)
        #expect(codec.decode(event)?.content.pricing == content.pricing)
    }

    @Test func attributesAreWrittenAsSpecsAndReadByTheSchema() throws {
        var content = Samples.content()
        content.attributes = [
            Samples.colours: .choice(["red", "blue"]),
            Samples.deposit: .money(50, currencyCode: "EUR"),
            Samples.serviced: .flag(false),
            Samples.availableFrom: .date(DateComponents(year: 2027, month: 2, day: 1))
        ]
        let (_, tags) = try codec.encode(Samples.listing(content: content))

        #expect(tags.filter { $0.name == "spec" }.map(\.fields) == [
            ["spec", "available-from", "2027-02-01"],
            ["spec", "colours", "blue"],
            ["spec", "colours", "red"],
            ["spec", "deposit", "50", "EUR"],
            ["spec", "serviced", "false"]
        ])
    }

    @Test func specsTheSchemaDoesntKnowOrCantReadAreLeftOut() throws {
        let event = try UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: .classifiedListing,
            tags: [
                .identifier("other-client"), Event.Tag("title", ["A bicycle"]), Event.Tag("t", ["bicycles"]),
                Event.Tag("spec", ["frame-size", "large"]),
                Event.Tag("spec", ["serviced", "true"]),
                Event.Tag("spec", ["wheels", "2"]),
                Event.Tag("spec", ["available-from", "2027-13-01"])
            ],
            createdAt: Samples.now
        ).signed(with: Samples.seller)

        #expect(codec.decode(event)?.content.attributes == [Samples.serviced: .flag(true)])
    }

    @Test func photosMustBeUploadedFirst() {
        var content = Samples.content()
        content.photos.append(Listing.Photo(id: .sample("photo-2")))
        #expect(throws: AreaPostError.invalid(field: "image")) {
            try codec.encode(Samples.listing(content: content))
        }
    }

    // MARK: Reading

    @Test func anotherClientsListingReads() throws {
        let event = try UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: .classifiedListing,
            tags: [
                .identifier("lh2j8ha"), Event.Tag("title", ["A bicycle"]), Event.Tag("price", ["300", "EUR"]),
                Event.Tag("status", ["sold"]), Event.Tag("t", ["vehicles"]), Event.Tag("t", ["bicycles"]),
                Event.Tag("t", ["used"]), Event.Tag("image", ["https://media.example.com/a.jpg", "800x600"]),
                Event.Tag("image", ["http://tracker.example.com/b.jpg"]), Event.Tag("g", ["u281z"])
            ],
            content: "Good as new.",
            createdAt: Samples.now
        ).signed(with: Samples.seller)

        let listing = try #require(codec.decode(event))

        #expect(listing.id == .sample("lh2j8ha"))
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
        let event = try UnsignedEvent(
            author: Samples.seller.publicKey,
            kind: .classifiedListing,
            tags: [.identifier("x"), Event.Tag("title", ["A boat"]), Event.Tag("t", ["boats"])],
            createdAt: Samples.now
        ).signed(with: Samples.seller)

        #expect(codec.decode(event) == nil)
    }

    @Test func anEventOfAnotherKindIsntAListing() throws {
        let event = try event(of: Samples.listing(), kind: 30403)

        #expect(codec.decode(event) == nil)
    }

    @Test func theKindIsTheAppsChoice() throws {
        let codec = ListingEventCodec(format: ListingEventFormat(kind: 30999), categories: try Samples.categories())
        let listing = Samples.listing(content: Self.placedContent())
        let event = try event(of: listing, kind: 30999)

        #expect(codec.kinds == [30999])
        #expect(try codec.kind(for: .replaceable(.sample(Samples.postKey))) == 30999)
        #expect(codec.decode(event) == Self.readBack(listing))
        #expect(self.codec.decode(event) == nil)
    }

    @Test func aListingsAddressIsOneOfTheFormatsKind() throws {
        let address = Event.Address(kind: 30402, author: Samples.seller.publicKey, identifier: Samples.postKey)

        #expect(codec.address(of: Samples.listingID) == address)
        #expect(codec.address(of: .sample("30403:\(Samples.seller.publicKey.hexEncodedString()):write-1")) == nil)
        #expect(codec.address(of: .sample(Samples.postKey)) == nil)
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
        let read = try #require(codec.decision(from: label.signed(with: Samples.moderator)))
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
                author: Samples.moderator.publicKey, kind: .label, tags: tags, createdAt: Samples.now
            )
            let signed = try label.signed(with: Samples.moderator)
            #expect(codec.decision(from: signed) == nil)
        }
    }
}
