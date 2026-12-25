import Foundation
import NamusKitListings
import NamusKitModeration
import NamusKitPlaces
import Testing

/// Every value the kit keeps comes back from its coded form as it was, with each of its cases and parts.
struct CodableTests {
    /// `value`, encoded and decoded.
    static func roundTrip<Value: Codable>(_ value: Value) throws -> Value {
        try JSONDecoder().decode(Value.self, from: JSONEncoder().encode(value))
    }

    /// A listing with every part filled in.
    static let fullListing: Listing = {
        var listing = Samples.bicycle(
            expirationDate: Samples.day(20),
            placements: [Samples.placement(endDate: Samples.day(3))],
            moderation: ListingModeration(
                decision: ModerationDecision(
                    outcome: .amended,
                    reasons: [.init(id: "wrong-category", title: "Listed in the wrong category", details: "Moved.")],
                    decisionDate: Samples.day(-2),
                    isAutomated: true,
                    appeal: .init(deadlineDate: Samples.day(5), state: .open)
                ),
                fields: [.category, .attribute(Samples.frameSize)],
                previousCategoryID: .sample("sports")
            )
        )
        listing.content.attributes = [
            Samples.frameSize: .number(56),
            .sample("colour"): .text("Racing green"),
            .sample("deposit"): .money(50, currencyCode: "EUR"),
            .sample("gears"): .choice(["ten-speed", "eleven-speed"]),
            .sample("has-lights"): .flag(true),
            .sample("free-from"): .date(DateComponents(year: 2027, month: 2, day: 1))
        ]
        listing.content.photos[0].caption = "The bicycle from the side"
        listing.content.locality?.coordinate = Coordinate(latitude: 51.5, longitude: -0.12)
        listing.closing = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.now)
        listing.statistics = Listing.Statistics(views: 120, saves: 9, inquiries: 4)
        listing.revision = "7"
        listing.warning = ContentWarning(reason: "Shows an injury", source: .operator)
        return listing
    }()

    /// A schema with an attribute of every kind, conditions of every kind, and options in groups.
    static let fullSchema = ListingSchema(
        title: .init(length: 5...80),
        details: .init(length: 10...2_000),
        photos: 1...12,
        price: .init(bounds: 1...10_000, allowsRange: true, periods: [.month, .year], allowsNegotiable: false),
        requiresLocality: true,
        attributes: [
            ListingAttribute(
                key: .sample("colour"),
                title: "Colour",
                kind: .text(length: 1...30, isMultiline: false),
                help: "As it looks in daylight"
            ),
            ListingAttribute(
                key: Samples.frameSize,
                title: "Frame size",
                kind: .number(bounds: 40...70, step: 0.5, measure: .length(.centimeters)),
                isRequired: true,
                uses: [.entry, .filter, .quickFilter, .keySpec],
                isFixedOnceLive: true
            ),
            ListingAttribute(key: .sample("deposit"), title: "Deposit", kind: .money(bounds: nil, period: .month)),
            ListingAttribute(
                key: .sample("gears"),
                title: "Gears",
                kind: .choice(.init(
                    options: .listed([
                        .init(id: "ten-speed", title: "Ten speed", searchTerms: ["10"], group: .init(
                            title: "Speeds",
                            indexTitle: "S"
                        )),
                        .init(id: "eleven-speed", title: "Eleven speed", condition: .not(.isOn(.sample("has-lights"))))
                    ]),
                    allowsMultiple: true,
                    chosenCount: 1...2,
                    isSearchable: true
                )),
                condition: .all([
                    .any([.chosen(.sample("type"), anyOf: ["road", "gravel"]), .isOn(.sample("has-lights"))]),
                    .not(.isOn(.sample("is-kids")))
                ])
            ),
            ListingAttribute(
                key: .sample("model"),
                title: "Model",
                kind: .choice(.init(options: .loaded(dependsOn: [.sample("make")])))
            ),
            ListingAttribute(key: .sample("has-lights"), title: "Lights", kind: .flag, uses: []),
            ListingAttribute(key: .sample("free-from"), title: "Free from", kind: .date(daysFromToday: 0...90)),
            ListingAttribute(
                key: .sample("made"), title: "Made in", kind: .number(bounds: nil, step: nil, measure: .year)
            )
        ]
    )

    @Test("A listing with every part comes back as it was")
    func listing() throws {
        #expect(try Self.roundTrip(Self.fullListing) == Self.fullListing)
        #expect(try Self.roundTrip(Samples.bicycle()) == Samples.bicycle())
    }

    @Test("A category with a schema of every kind of attribute comes back as it was")
    func category() throws {
        let category = ListingCategory(
            id: Samples.bicycles, parentID: .sample("sports"), title: "Bicycles", schema: Self.fullSchema
        )
        #expect(try Self.roundTrip(category) == category)
        let group = ListingCategory(id: .sample("sports"), title: "Sports")
        #expect(try Self.roundTrip(group) == group)
        #expect(try Self.roundTrip(ListingSchema(price: nil)) == ListingSchema(price: nil))
    }

    @Test("A listing's content keeps its attributes as an object keyed by each attribute's key")
    func attributesAreAnObject() throws {
        let data = try JSONEncoder().encode(Self.fullListing.content)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let attributes = try #require(object["attributes"] as? [String: Any])
        #expect(Set(attributes.keys) == ["frame-size", "colour", "deposit", "gears", "has-lights", "free-from"])
    }

    @Test("Every kind of problem comes back as it was")
    func problems() throws {
        let kinds: [ListingProblem.Kind] = [
            .missing, .tooShort(minimum: 5), .tooLong(maximum: 80), .belowMinimum(1), .aboveMaximum(10_000),
            .notOnStep(0.5), .notAnOption, .tooFewChosen(minimum: 1), .tooManyChosen(maximum: 2), .tooEarly, .tooLate,
            .wrongKind, .notApplicable, .fixed, .rejected(code: "WORDING-17", message: nil),
            .rejected(code: "WORDING-18", message: "Mentions a phone number")
        ]
        let fields: [ListingField] = [
            .category, .title, .details, .price, .photos, .locality, .attribute(Samples.frameSize)
        ]
        let problems = kinds.map { ListingProblem(.title, $0) } + fields.map { ListingProblem($0, .missing) }
        #expect(try Self.roundTrip(problems) == problems)
    }

    @Test("An offer and every step of one come back as they were")
    func offers() throws {
        let offer = OfferTests.offer(
            counters: [OfferTests.sellersCounter], state: .countered, expirationDate: Samples.day(1)
        )
        #expect(try Self.roundTrip(offer) == offer)
        let id = ListingOffer.ID.sample("offer-1")
        let steps: [ListingOffer.Step] = [
            .make(id, listing: .sample("bike-1"), amount: 400, currencyCode: "EUR"),
            .respond(id, .counter(425.5)), .respond(id, .accept), .respond(id, .decline), .respond(id, .withdraw)
        ]
        #expect(try Self.roundTrip(steps) == steps)
    }

    @Test("Allowances and packages, with every purpose, source and grant, come back as they were")
    func allowancesAndPackages() throws {
        let scope = Allowance.Scope(categoryIDs: [Samples.bicycles], regionCodes: ["region-7"])
        let allowances = [
            Allowance(id: .sample("free-listings"), purpose: .listings, granted: 5, used: 2, source: .free),
            Allowance(
                id: .sample("tops"),
                purpose: .placement(.sample("top")),
                scope: scope,
                granted: nil,
                source: .package(.sample("top-week")),
                endDate: Samples.day(7),
                renewalDate: Samples.day(30)
            ),
            Allowance(id: .sample("tours"), purpose: .other("video-tours"), granted: 1, source: .free)
        ]
        #expect(try Self.roundTrip(allowances) == allowances)
        let package = ListingPackage(
            id: .sample("top-week"),
            title: "A week at the top",
            grants: [
                .listings(count: 10), .placement(.sample("top"), duration: .seconds(7 * 86_400), count: 1),
                .other("video-tours", count: 2)
            ],
            scope: scope,
            validity: .seconds(30 * 86_400),
            price: 9.99,
            currencyCode: "EUR",
            storeProductID: "com.example.top-week",
            appliesToOneListing: true
        )
        #expect(try Self.roundTrip(package) == package)
    }

    @Test("A saved search, with every kind of constraint, area and order, comes back as it was")
    func savedSearches() throws {
        let around = try #require(Coordinate(latitude: 51.5, longitude: -0.12))
        let sorts: [ListingQuery.Sort] = [
            .relevance, .newest, .priceLowToHigh, .priceHighToLow, .nearest, .custom("ending-soon")
        ]
        let searches = sorts.map { sort in
            SavedSearch(
                id: .sample("search-1"),
                name: "Road bicycles nearby",
                query: ListingQuery(
                    text: "road bicycle",
                    categoryID: Samples.bicycles,
                    constraints: [
                        Samples.frameSize: .between(.init(lower: 52, upper: 56)),
                        .sample("gears"): .anyOf(["ten-speed"]),
                        .sample("has-lights"): .isOn
                    ],
                    price: .init(upper: 600),
                    area: .around(around, radius: .kilometers(5)),
                    sort: sort
                ),
                alerts: .daily,
                creationDate: Samples.day(-3),
                lastViewedDate: Samples.day(-1),
                newListingCount: 4
            )
        }
        #expect(try Self.roundTrip(searches) == searches)
        let inRegion = SavedSearch(
            name: "Anything", query: ListingQuery(area: .region("region-7")), creationDate: Samples.now
        )
        #expect(try Self.roundTrip(inRegion) == inRegion)
    }

    @Test("A saved listing comes back as it was, the listing's identifier as a bare string")
    func savedListings() throws {
        let saved = SavedListing(listingID: .sample("bike-1"), savedDate: Samples.day(-2))
        #expect(try Self.roundTrip(saved) == saved)
        let object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(saved)) as? [String: Any]
        )
        #expect(object["listingID"] as? String == "bike-1")
    }

    @Test("A draft, with the backend's refusal, comes back as it was")
    func drafts() throws {
        let draft = ListingDraft(
            id: .sample("draft-1"),
            listingID: .sample("bike-1"),
            baseRevision: "7",
            categoryID: Samples.bicycles,
            content: Self.fullListing.content,
            creationDate: Samples.day(-1),
            modificationDate: Samples.now,
            refusal: .invalid([ListingProblem(.title, .rejected(code: "WORDING-17", message: nil))])
        )
        #expect(try Self.roundTrip(draft) == draft)
    }

    @Test("A change, with every request and state, comes back as it was")
    func writes() throws {
        let requests = ListingWriteTests.requests.map(\.request)
        let states: [ListingWrite.State] = [
            .waiting, .sending, .applied, .failed(.rateLimited(retryAfter: .seconds(5)))
        ]
        let writes = requests.flatMap { request in
            states.map { ListingWrite(id: .sample("write-1"), request: request, state: $0, creationDate: Samples.now) }
        }
        #expect(try Self.roundTrip(writes) == writes)
    }
}
