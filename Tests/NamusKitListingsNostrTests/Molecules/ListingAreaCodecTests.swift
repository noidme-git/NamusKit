import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The codec as the body of an area post: a listing is always a replaceable post of the format's kind, whose event the
/// area's mapping completes and reads back, and whose size is bounded by what the app's relay publishes it takes.
struct ListingAreaCodecTests {
    let codec: ListingEventCodec

    init() throws {
        codec = ListingEventCodec(categories: try Samples.categories())
    }

    /// The post of `listing` at its key, filed in the town square's cells from length 3 to 6 and under its category's
    /// path, as `AreaListingService` posts it.
    static func draft(of listing: Listing) -> AreaPost<Listing>.Draft {
        AreaPost<Listing>.Draft(
            body: listing,
            scope: AreaScope(Samples.square, lengths: 3...6),
            persistence: .replaceable(.sample(Samples.postKey)),
            topics: ["vehicles", "bicycles"],
            expirationDate: listing.expirationDate
        )
    }

    /// The signed event the mapping makes of `listing`'s post, dated now.
    func event(of listing: Listing, through mapping: AreaEventMapping<ListingEventCodec>) throws -> Event {
        try mapping.event(for: Self.draft(of: listing), author: Samples.seller.publicKey, createdAt: Samples.now)
            .signed(with: Samples.seller)
    }

    @Test func aListingRoundTripsThroughTheAreasMapping() throws {
        let mapping = AreaEventMapping(codec: codec)
        var listing = Samples.listing()
        listing.content.locality?.coordinate = AreaScope(Samples.square, lengths: 3...6).center
        listing.content.attributes = [
            Samples.model: .text("Sprint 3"),
            Samples.frameSize: .number(56.5),
            Samples.deposit: .money(50, currencyCode: "EUR"),
            Samples.colours: .choice(["red", "blue"]),
            Samples.serviced: .flag(true),
            Samples.availableFrom: .date(DateComponents(year: 2027, month: 2, day: 1))
        ]

        let event = try event(of: listing, through: mapping)
        let post = try #require(mapping.post(from: event))

        #expect(event.kind == .classifiedListing)
        #expect(event.identifier == Samples.postKey)
        #expect(post.body == listing)
        #expect(post.author == Samples.sellerID)
    }

    @Test func aListingIsAlwaysAReplaceablePostOfTheFormatsKind() throws {
        #expect(codec.kinds == [.classifiedListing])
        #expect(try codec.kind(for: .replaceable(.sample(Samples.postKey))) == .classifiedListing)
        #expect(throws: AreaPostError.unsupported) { try codec.kind(for: .stored) }
        #expect(throws: AreaPostError.unsupported) { try codec.kind(for: .ephemeral) }
    }

    @Test func theCodecWritesNoTagTheAreasMappingOwns() throws {
        let (_, tags) = try codec.encode(Samples.listing())

        #expect(Set(tags.map(\.name)).isDisjoint(with: ["d", "g", "t", "L", "l", "expiration"]))
    }

    /// The sample listing with `count` photos, each with its address, its thumbnail's and a caption.
    static func listing(withPhotos count: Int) -> Listing {
        var content = Samples.content()
        content.photos = (0..<count).map { index in
            Listing.Photo(
                id: .sample("photo-\(index)"),
                url: URL(string: "https://media.example.com/photo-\(index).jpg"),
                thumbnailURL: URL(string: "https://media.example.com/photo-\(index)-small.jpg"),
                caption: "The bicycle from one side"
            )
        }
        return Samples.listing(content: content)
    }

    @Test func detailsThatMakeTheEventTooLargeAreAProblemWithTheContentBeforeItsSigned() throws {
        let fits = Samples.listing(content: Samples.content(details: String(repeating: "a", count: 28_000)))
        let tooLong = Samples.listing(content: Samples.content(details: String(repeating: "a", count: 32_000)))

        _ = try codec.encode(fits)
        #expect(throws: AreaPostError.invalid(field: "content")) { try codec.encode(tooLong) }
        #expect(ListingEventFormat().maximumEventBytes == 32_768)
    }

    @Test func photosThatMakeTheEventTooLargeMakeItTooLargeBeforeItsSigned() throws {
        _ = try codec.encode(Self.listing(withPhotos: 20))
        #expect(throws: AreaPostError.tooLarge) { try codec.encode(Self.listing(withPhotos: 300)) }
    }

    @Test func theRelaysPublishedMessageLengthBoundsTheEvent() throws {
        var limits = RelayLimits.conservative
        limits.maxMessageLength = 8_000
        let format = ListingEventFormat(relayLimits: limits)
        let codec = ListingEventCodec(format: format, categories: try Samples.categories())
        let listing = Samples.listing(content: Samples.content(details: String(repeating: "a", count: 7_000)))

        #expect(codec.format.maximumEventBytes == 7_990)
        #expect(throws: AreaPostError.invalid(field: "content")) { try codec.encode(listing) }
        #expect(throws: AreaPostError.tooLarge) { try codec.encode(Self.listing(withPhotos: 60)) }
        _ = try self.codec.encode(listing)
        _ = try self.codec.encode(Self.listing(withPhotos: 60))
    }

    @Test func theRelaysPublishedContentLengthBoundsTheDetailsInCodePoints() throws {
        var limits = RelayLimits.conservative
        limits.maxContentLength = 10
        let format = ListingEventFormat(relayLimits: limits)
        let codec = ListingEventCodec(format: format, categories: try Samples.categories())

        // Ten code points, and thirteen: each vowel sign is one of its own.
        _ = try codec.encode(Samples.listing(content: Samples.content(details: "साइकिल ठीक")))
        #expect(throws: AreaPostError.invalid(field: "content")) {
            try codec.encode(Samples.listing(content: Samples.content(details: "साइकिल ठीक है")))
        }
    }

    @Test func anOversizeListingIsRefusedByTheAreasMappingToo() throws {
        let mapping = AreaEventMapping(codec: codec)
        let tooLong = Samples.listing(content: Samples.content(details: String(repeating: "a", count: 32_000)))
        let tooLarge = Self.listing(withPhotos: 300)

        #expect(throws: AreaPostError.invalid(field: "content")) {
            try mapping.event(for: Self.draft(of: tooLong), author: Samples.seller.publicKey, createdAt: Samples.now)
        }
        #expect(throws: AreaPostError.tooLarge) {
            try mapping.event(for: Self.draft(of: tooLarge), author: Samples.seller.publicKey, createdAt: Samples.now)
        }
    }
}
