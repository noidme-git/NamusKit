import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The relay vectors' `listing-events` area: the events a marketplace's relay receives for listings, and what the kit
/// reads each as, so a relay's write policy can check that it takes every event the kit sends and refuses the ones
/// the kit wouldn't read.
///
/// The valid events are the ones the service sends: the seller posts a listing on 15 January 2027 at 08:00 UTC, sells
/// it a minute later and deletes it a minute after that, in a marketplace in euros that files listings by category
/// and place alone, with no price bands, so the events carry no price labels (the `area-tags` vectors have labels).
/// The invalid ones are the first listing's event with one thing changed, which the case's name says. Each event is
/// unsigned, with its ID.
@Suite(.timeLimit(.minutes(1)))
struct ListingEventVectorTests {
    /// What the kit reads a listing's event as: its address, its category and state, the title and price a relay
    /// checks the shape of, its photos, and where it's filed, until when.
    struct Reading: Encodable, Sendable {
        let address: String
        let category: String
        let state: String
        let title: String
        let price: PriceReading?
        let photos: [String]
        let cells: [String]
        let topics: [String]
        let expiration: Int?
    }

    /// What the kit reads a listing's price as: its amounts in decimal digits, its currency and period, and whether
    /// its owner takes offers.
    struct PriceReading: Encodable, Sendable {
        let amount: String
        let upTo: String?
        let currency: String
        let period: String?
        let negotiable: Bool
    }

    /// What goes in: the event.
    struct Input: Encodable, Sendable {
        let event: UnsignedEvent
    }

    /// What the kit makes of it: the listing it reads, the addresses a deletion takes down, or a refusal.
    struct Expect: Encodable, Sendable {
        var listing: Reading?
        var deletes: [String]?
        var refused: Bool?
    }

    /// One case: its name, its event, and what the kit reads it as.
    struct Sample: Sendable {
        let name: String
        let event: UnsignedEvent
        let expect: Expect
    }

    /// The events the app's relay is sent when the seller posts `content` in the sample category, then sells it a
    /// minute later, deletes it a minute after that, or both.
    static func sent(
        _ content: ListingContent = Samples.content(),
        selling: Bool = false,
        deleting: Bool = false
    ) async throws -> [Event] {
        let clock = ManualClock(startDate: Samples.now)
        let relay = InMemoryRelay(url: Marketplace.appURL, now: { clock.date })
        let service = NostrListingService(
            relays: relay,
            signer: LocalSigner(Samples.seller),
            people: .npub,
            codec: ListingEventCodec(categories: try Samples.categories()),
            configuration: .init(
                relay: Marketplace.appURL, indexing: ListingIndexing(currencyCode: "EUR", priceBands: [])
            ),
            store: InMemoryFileStore(),
            photos: nil,
            moderation: nil,
            now: { clock.date },
            log: .disabled
        )
        let id = try await service.create(in: Samples.bicycles, content, key: Samples.write).id
        if selling {
            clock.advance(by: .seconds(60))
            let sale = Listing.Closing(outcome: .completed, closedDate: clock.date)
            _ = try await service.apply(.close, to: id, closing: sale, key: .sample("sell-1"))
        }
        if deleting {
            clock.advance(by: .seconds(60))
            try await service.delete(id, key: .sample("delete-1"))
        }
        return await relay.receivedEvents
    }

    /// What the kit reads `event` as, signed by the seller.
    static func reading(_ event: UnsignedEvent) async throws -> Expect {
        let signed = try await LocalSigner(Samples.seller).sign(event)
        let codec = ListingEventCodec(categories: try Samples.categories())
        let mapping = AreaEventMapping(codec: codec, labelNamespace: codec.format.labelNamespace)
        if let targets = signed.deletionTargets {
            return Expect(deletes: targets.addresses.map(\.tagValue).sorted())
        }
        guard let post = mapping.post(from: signed), let address = signed.address else {
            return Expect(refused: true)
        }
        let content = post.body.content
        return Expect(listing: Reading(
            address: address.tagValue,
            category: post.body.categoryID.rawValue,
            state: post.body.state.rawValue,
            title: content.title,
            price: content.pricing.map { pricing in
                PriceReading(
                    amount: "\(pricing.amount)",
                    upTo: pricing.upperAmount.map { "\($0)" },
                    currency: pricing.currencyCode,
                    period: pricing.period?.rawValue,
                    negotiable: pricing.isNegotiable
                )
            },
            photos: content.photos.compactMap { $0.url?.absoluteString },
            cells: post.scope.cells.map(\.rawValue),
            topics: post.topics.sorted(),
            expiration: post.expirationDate.map { Int($0.timeIntervalSince1970) }
        ))
    }

    /// The listing's event, unsigned, with its kind and its tags changed as given.
    static func changed(
        _ event: Event,
        kind: Event.Kind? = nil,
        tags change: ([Event.Tag]) -> [Event.Tag] = { $0 }
    ) -> UnsignedEvent {
        UnsignedEvent(
            author: event.author, kind: kind ?? event.kind, tags: change(event.tags), content: event.content,
            createdAt: event.createdAt
        )
    }

    /// The sample listing at a place, for the chain of its cells.
    static func placed(at latitude: Double, _ longitude: Double) throws -> ListingContent {
        let coordinate = try #require(Coordinate(latitude: latitude, longitude: longitude))
        var content = Samples.content()
        content.locality = Listing.Locality(name: "", coordinate: coordinate)
        return content
    }

    /// Each kind of listing the service sends, and its sale and deletion.
    static func sentEvents() async throws -> [(String, Event)] {
        var rental = Samples.content()
        rental.pricing = Listing.Pricing(amount: 900, upperAmount: 1_200, currencyCode: "EUR", period: .month)
        rental.photos = []
        var everyAttribute = Samples.content()
        everyAttribute.attributes = [
            Samples.model: .text("Sprint 3"),
            Samples.frameSize: .number(56.5),
            Samples.deposit: .money(50, currencyCode: "EUR"),
            Samples.colours: .choice(["red", "blue"]),
            Samples.serviced: .flag(true),
            Samples.availableFrom: .date(DateComponents(year: 2027, month: 2, day: 1))
        ]
        var free = Samples.content(details: "Free to whoever collects it.")
        free.pricing = nil
        free.photos = []
        free.attributes = [:]
        free.locality = Listing.Locality(name: "", coordinate: Samples.square)
        let oldCity = try #require(Coordinate(latitude: 12.925, longitude: 77.593))
        let devanagari = ListingContent(
            title: "पुरानी साइकिल",
            details: "अच्छी हालत में, नए टायर।",
            pricing: Listing.Pricing(amount: 4_500, currencyCode: "INR"),
            locality: Listing.Locality(name: "पुराना शहर", coordinate: oldCity)
        )
        let soldThenDeleted = try await sent(selling: true, deleting: true)
        let deleted = try await sent(deleting: true)
        return [
            ("listing-bicycle", try #require(try await sent().first)),
            ("listing-rental-by-the-month", try #require(try await sent(rental).first)),
            ("listing-every-attribute-kind", try #require(try await sent(everyAttribute).first)),
            ("listing-free-without-a-price-or-photos", try #require(try await sent(free).first)),
            ("listing-devanagari", try #require(try await sent(devanagari).first)),
            ("chain-southern-hemisphere", try #require(try await sent(placed(at: -33.8688, 151.2093)).first)),
            ("chain-near-the-antimeridian", try #require(try await sent(placed(at: -17.7134, 179.9985)).first)),
            ("chain-on-the-equator", try #require(try await sent(placed(at: 0.0001, 0.0001)).first)),
            ("listing-sold", soldThenDeleted[1]),
            ("deletion-after-the-sale", soldThenDeleted[2]),
            ("deletion-of-a-live-listing", deleted[1])
        ]
    }

    /// The bicycle's event with one thing changed, as each name says.
    static func brokenEvents(of bicycle: Event) -> [(String, UnsignedEvent)] {
        [
            ("invalid-no-key", changed(bicycle) { $0.filter { $0.name != "d" } }),
            ("invalid-inactive-kind", changed(bicycle, kind: Event.Kind(rawValue: 30_403))),
            ("invalid-no-cells", changed(bicycle) { $0.filter { $0.name != "g" } }),
            ("invalid-cells-not-one-chain", changed(bicycle) { tags in
                tags.map { $0.name == "g" && $0.value == "u281z7" ? Event.Tag("g", ["u4pruy"]) : $0 }
            }),
            ("invalid-two-cells-of-one-length", changed(bicycle) { tags in
                tags.flatMap { $0.name == "g" && $0.value == "u281z" ? [$0, Event.Tag("g", ["u281y"])] : [$0] }
            }),
            ("invalid-category-not-in-the-catalogue", changed(bicycle) { tags in
                tags.filter { $0.name != "t" } + [Event.Tag("t", ["boats"])]
            })
        ]
    }

    /// Every case of the area, in the order its file keeps them.
    static func samples() async throws -> [Sample] {
        let sent = try await sentEvents()
        let bicycle = sent[0].1
        var samples: [Sample] = []
        for (name, event) in sent.map({ ($0.0, changed($0.1)) }) + brokenEvents(of: bicycle) {
            samples.append(Sample(name: name, event: event, expect: try await reading(event)))
        }
        return samples
    }

    @Test func aListingIsFiledInItsChainUnderItsCategoryAndKeyUntilItsExpiry() async throws {
        let event = try #require(try await Self.sent().first)

        #expect(event.kind == .listing)
        #expect(event.tags(named: "d").map(\.fields) == [["d", Samples.postKey]])
        #expect(event.tags(named: "g").compactMap(\.value) == ["u28", "u281", "u281z", "u281z7"])
        #expect(event.tags(named: "t").compactMap(\.value) == ["bicycles", "vehicles"])
        #expect(event.tags(named: "expiration").compactMap(\.value) == ["1802592000"])
    }

    @Test func aSaleSendsTheSoldVersionAndADeletionNamesTheAddressAndItsKind() async throws {
        let events = try await Self.sent(selling: true, deleting: true)

        #expect(events.map(\.kind) == [.listing, .listing, .deletion])
        #expect(events[1].tags(named: "status").compactMap(\.value) == ["sold"])
        #expect(events[2].tags.map(\.fields) == [["a", Samples.listingID.rawValue], ["k", "30402"]])
    }

    @Test func theKitReadsEveryEventItSendsAndRefusesEachBrokenOne() async throws {
        let samples = try await Self.samples()

        for sample in samples {
            let isBroken = sample.name.hasPrefix("invalid-")
            #expect((sample.expect.refused == true) == isBroken, "\(sample.name)")
        }
        #expect(samples.first { $0.name == "listing-sold" }?.expect.listing?.state == "closed")
        #expect(samples.first { $0.name == "deletion-after-the-sale" }?.expect.deletes == [Samples.listingID.rawValue])
    }

    // MARK: The area

    @Test func theListingEventsAreaIsWhatTheKitMakes() async throws {
        let cases = try await Self.samples().map { sample in
            RelayVectors.Case(sample.name, input: Input(event: sample.event), expect: sample.expect)
        }
        try RelayVectors.check(area: "listing-events", cases)
    }
}
