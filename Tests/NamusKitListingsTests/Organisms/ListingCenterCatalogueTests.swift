import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// What the catalogue offers a draft, what an allowance leaves, and redeeming a package: an attribute's options given
/// the values chosen, the allowance a listing would use in the policy's order with the changes on their way taken
/// off, and a package's grant kept at once.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterCatalogueTests {
    typealias Option = ListingAttribute.Option

    // MARK: Options

    @Test("A listed attribute's options are those whose condition holds, without asking the backend")
    func listedOptions() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let electric: [ListingAttribute.Key: AttributeValue] = [BicycleSchema.kind: .choice(["electric"])]
        let road: [ListingAttribute.Key: AttributeValue] = [BicycleSchema.kind: .choice(["road"])]
        let center = fixture.center

        let forElectric = try await center.options(for: BicycleSchema.gears, in: Samples.bicycles, given: electric)
        let forRoad = try await center.options(for: BicycleSchema.gears, in: Samples.bicycles, given: road)
        #expect(forElectric.map(\.id) == ["single"])
        #expect(forRoad.map(\.id) == ["single", "derailleur"])
        #expect(await fixture.service.requests.contains { $0.kind == .options } == false)
    }

    @Test("Loaded options come from the backend once for the values they depend on, until the catalogue is refreshed")
    func loadedOptions() async throws {
        let fixture = CenterFixture(loadedOptions: [BicycleSchema.model: [
            Option(id: "racer", title: "Racer", condition: .chosen(BicycleSchema.kind, anyOf: ["road"])),
            Option(id: "climber", title: "Climber", condition: .chosen(BicycleSchema.kind, anyOf: ["mountain"]))
        ]])
        try await fixture.start()
        let center = fixture.center
        let road: [ListingAttribute.Key: AttributeValue] = [BicycleSchema.kind: .choice(["road"])]
        var roadAt58 = road
        roadAt58[BicycleSchema.frameSize] = .number(58)

        let first = try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: road)
        let again = try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: roadAt58)
        #expect(first.map(\.id) == ["racer"])
        #expect(again == first)
        #expect(await fixture.service.requests.count { $0.kind == .options } == 1)

        let mountain = try await center.options(
            for: BicycleSchema.model, in: Samples.bicycles, given: [BicycleSchema.kind: .choice(["mountain"])]
        )
        #expect(mountain.map(\.id) == ["climber"])
        await center.refresh([.categories])
        _ = try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: road)
        #expect(await fixture.service.requests.count { $0.kind == .options } == 3)
    }

    @Test("The loaded options kept are the last 50 asked")
    func loadedOptionsKeptAreBounded() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let center = fixture.center
        func ask(_ number: Int) async throws {
            let chosen: [ListingAttribute.Key: AttributeValue] = [BicycleSchema.kind: .choice(["kind-\(number)"])]
            _ = try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: chosen)
        }
        for number in 0...50 {
            try await ask(number)
        }
        try await ask(50)
        #expect(await fixture.service.requests.count { $0.kind == .options } == 51)
        try await ask(0)
        #expect(await fixture.service.requests.count { $0.kind == .options } == 52)
    }

    @Test("An attribute the catalogue held doesn't have as a choice has no options")
    func optionsNotFound() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let center = fixture.center
        await #expect(throws: ListingsError.notFound) {
            try await center.options(for: BicycleSchema.frameSize, in: Samples.bicycles, given: [:])
        }
        await #expect(throws: ListingsError.notFound) {
            try await center.options(for: .sample("wheels"), in: Samples.bicycles, given: [:])
        }
        await #expect(throws: ListingsError.notFound) {
            try await center.options(for: BicycleSchema.gears, in: .sample("gardens"), given: [:])
        }
    }

    // MARK: Allowances

    static let free = Allowance(
        id: .sample("allowance-free"), purpose: .listings,
        scope: Allowance.Scope(categoryIDs: [CenterFixture.sports.id]), granted: 1, source: .free,
        endDate: Samples.day(10)
    )
    static let bought = Allowance(
        id: .sample("allowance-bought"), purpose: .listings, granted: 5, source: .package(.sample("pack-5")),
        endDate: Samples.day(3)
    )

    @Test("The allowance a listing would use follows the policy's order, and covers a category through its parent")
    func allowanceOrder() async throws {
        for (order, expected) in [
            (AllowanceLedger.Order.endingSoonest, AllowanceLedger.Choice.available(Self.bought.id, remaining: 5)),
            (.freeFirst, .available(Self.free.id, remaining: 1))
        ] {
            let fixture = CenterFixture(policy: ListingCenter.Policy(allowanceOrder: order))
            await fixture.service.setAllowances([Self.free, Self.bought])
            try await fixture.start()
            let choice = await fixture.center.allowanceChoice(for: .listings, in: Samples.bicycles, regionCode: nil)
            #expect(choice == expected)
        }
    }

    @Test("A listing on its way takes its use off the allowance it would use")
    func allowanceHeldByCreate() async throws {
        let fixture = CenterFixture(policy: ListingCenter.Policy(allowanceOrder: .freeFirst))
        await fixture.service.setAllowances([Self.free, Self.bought])
        try await fixture.start()
        await fixture.service.setError(.networkUnavailable, for: .create)
        let draft = try await fixture.draft()
        _ = try await fixture.center.submit(draft.id)

        let choice = await fixture.center.allowanceChoice(for: .listings, in: Samples.bicycles, regionCode: nil)
        #expect(choice == .available(Self.bought.id, remaining: 5))
        let outside = await fixture.center.allowanceChoice(for: .listings, in: .sample("gardens"), regionCode: nil)
        #expect(outside == .available(Self.bought.id, remaining: 5))
    }

    /// A bought allowance for five listings anywhere that ends after ``free``, so the backend uses the free one first.
    static let boughtLater = Allowance(
        id: .sample("allowance-bought-later"), purpose: .listings, granted: 5, source: .package(.sample("pack-5")),
        endDate: Samples.day(20)
    )

    @Test("A listing posted keeps its use taken off once applied: the allowances are read again", arguments: [
        ([ListingCenterCatalogueTests.free], AllowanceLedger.Choice.exhausted(renewalDate: nil)),
        ([ListingCenterCatalogueTests.free, ListingCenterCatalogueTests.boughtLater],
         .available(ListingCenterCatalogueTests.boughtLater.id, remaining: 5))
    ])
    func allowanceReadAgainAfterPost(allowances: [Allowance], next: AllowanceLedger.Choice) async throws {
        let fixture = CenterFixture()
        await fixture.service.setAllowances(allowances)
        try await fixture.start()
        let center = fixture.center
        #expect(await center.allowanceChoice(for: .listings, in: Samples.bicycles, regionCode: nil)
            == .available(Self.free.id, remaining: 1))
        let reads = await fixture.service.requests.count { $0.kind == .allowances }

        let write = try await center.submit(try await fixture.draft().id)
        #expect(await center.outcome(of: write) == .applied)
        #expect(await eventually {
            await center.allowanceChoice(for: .listings, in: Samples.bicycles, regionCode: nil) == next
        })
        #expect(await fixture.service.requests.count { $0.kind == .allowances } == reads + 1)
    }

    @Test("A listing renewed reads the allowances again once applied, while listings are metered")
    func allowanceReadAgainAfterRenewal() async throws {
        let listing = Samples.bicycle(state: .expired)
        let fixture = CenterFixture(listings: [listing])
        await fixture.service.setAllowances([Self.free])
        try await fixture.start()
        let reads = await fixture.service.requests.count { $0.kind == .allowances }

        let write = try await fixture.center.apply(.renew, to: listing.id)
        #expect(await fixture.center.outcome(of: write) == .applied)
        #expect(await eventually { await fixture.service.requests.count { $0.kind == .allowances } == reads + 1 })
    }

    // MARK: Redeeming

    static let listingsPack = ListingPackage(
        id: .sample("pack-3"), title: "Three listings", grants: [.listings(count: 3)], price: 5, currencyCode: "EUR"
    )
    static let topWeek = ListingPackage(
        id: .sample("top-week"), title: "A week at the top",
        grants: [.placement(.sample("top"), duration: .seconds(7 * 86_400), count: 1)],
        price: 3, currencyCode: "EUR", appliesToOneListing: true
    )

    @Test("A package redeemed shows its allowances at once, and keeps them for the next launch")
    func redeemKeepsAllowances() async throws {
        let fixture = CenterFixture(packages: [Self.listingsPack])
        try await fixture.start()
        let order = PackageOrder(packageID: Self.listingsPack.id, paymentProof: "signed", key: ListingWrite.ID())

        let allowances = try await fixture.center.redeem(order)
        #expect(allowances.map(\.granted) == [3])
        #expect(await fixture.center.snapshot.allowances == allowances)
        let relaunched = fixture.relaunched()
        try await relaunched.start()
        #expect(await relaunched.snapshot.allowances == allowances)
    }

    @Test("A package for one listing shows the listing's placement at once")
    func redeemForOneListing() async throws {
        let listing = Samples.bicycle()
        let fixture = CenterFixture(listings: [listing], packages: [Self.topWeek])
        try await fixture.start()
        let order = PackageOrder(packageID: Self.topWeek.id, listingID: listing.id, key: ListingWrite.ID())

        _ = try await fixture.center.redeem(order)
        let kept = try #require(await fixture.center.snapshot.ownListings.first)
        #expect(kept.isSponsored(at: Samples.now))
    }

    @Test("A package the backend can't redeem throws its error and keeps nothing")
    func redeemRefused() async throws {
        let fixture = CenterFixture(packages: [Self.listingsPack])
        try await fixture.start()
        let order = PackageOrder(packageID: .sample("pack-9"), key: ListingWrite.ID())
        await #expect(throws: ListingsError.notFound) { try await fixture.center.redeem(order) }
        #expect(await fixture.center.snapshot.allowances.isEmpty)
    }
}
