import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Every operation of the listing centre that reads, keeps, sends or fails writes to the log it's given: at the level
/// docs/KITS.md sets, under "listings", each send under "listings.writes", and the outbox's own lines under "sync";
/// with identifiers redacted, and never a title, details, a caption, an amount, query text, a search's name, a
/// locality or coordinate, a photo's address or a report's details.
///
/// The tests feed ``Personal``'s data through every call and check that no message shows it. They drive
/// ``ListingCenter`` over ``InMemoryListingService``, so they sit with the organisms.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log the centre is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// The person's own bicycle, holding every piece of personal data a listing does.
    static var ownBicycle: Listing {
        var listing = Samples.bicycle(expirationDate: Samples.day(1))
        listing.content = Personal.content
        return listing
    }
}

// MARK: - Running, reading and keeping

extension LogCoverageTests {
    @Test("Starting, refreshing, reading and the files kept log counts, kinds and versions")
    func runningAndReading() async throws {
        let listing = Self.ownBicycle
        let fixture = makeFixture(account: Samples.buyer, listings: [listing])
        try await fixture.center.start()
        try await fixture.center.start()
        await fixture.service.setError(.serverUnavailable, for: .offers)
        await fixture.service.setError(.unsupported, for: .packages)
        await fixture.service.setError(.unsupported, for: .savedSearches)
        await fixture.center.refresh()
        _ = try await fixture.center.listing(listing.id)
        let save = try await fixture.center.setSaved(true, for: listing.id)
        _ = await fixture.center.outcome(of: save)
        await fixture.service.setError(.notFound, for: .listing)
        await #expect(throws: ListingsError.notFound) { try await fixture.center.listing(listing.id) }
        await fixture.center.stop()
        await fixture.center.stop()

        let viewed = try #require(try fixture.store.load("listings/cache/viewed"))
        try fixture.store.save(ListingCenterRelaunchTests.inVersion(2, viewed), to: "listings/cache/viewed")
        try fixture.store.save(Data([1, 0xFF]), to: "listings/cache/categories")
        try await fixture.relaunched().start()

        let category = "listings"
        expectEntry(.info, category, "Started with 0 drafts and 0 changes")
        expectEntry(.debug, category, "Asked to start while started: nothing to do")
        expectEntry(.info, category, "Refreshed the categories: 2 items")
        expectEntry(.warning, category, "Couldn't refresh the offers, so the copy held stays")
        expectEntry(.debug, category, "The backend has no packages: it's empty")
        expectEntry(.debug, category, "The backend keeps no savedSearches: the device's stay")
        expectEntry(.info, category, "Queued the saved listing \(token(save))")
        expectEntry(.info, "listings.writes", "Sent the saved listing \(token(save)): done")
        expectEntry(.info, category, "The saved listing \(token(listing.id)) has gone")
        expectEntry(.info, category, "Stopped")
        expectEntry(.debug, category, "Asked to stop while stopped: nothing to do")
        expectEntry(.notice, category, "The cached viewed is in version 2, newer than the kit reads: kept")
        expectEntry(.warning, category, "Couldn't read the cached categories: removed")
        expectNothingPersonal()
    }
}

// MARK: - Drafts and changes

extension LogCoverageTests {
    @Test("Drafts, their photos and a submit log the redacted identifiers and counts, never the content")
    func draftsAndPhotos() async throws {
        let fixture = makeFixture(policy: ListingCenter.Policy(maximumPhotoByteCount: 16))
        try await fixture.start()
        var draft = await fixture.center.makeDraft(in: Samples.bicycles)
        draft.content = Personal.content
        draft.content.title = "Zeb"
        try await fixture.center.saveDraft(draft)
        await #expect(throws: ListingsError.self) { try await fixture.center.submit(draft.id) }
        draft.content.title = Personal.title
        try await fixture.center.saveDraft(draft)
        await fixture.service.hold(.upload)
        _ = try await fixture.center.addPhoto(
            Data(count: 8), contentType: "image/jpeg", caption: Personal.caption, to: draft.id
        )
        await #expect(throws: ListingsError.self) {
            try await fixture.center.addPhoto(Data(count: 64), contentType: "image/jpeg", to: draft.id)
        }
        let create = try await fixture.center.submit(draft.id)
        await fixture.service.release(.upload)
        #expect(await fixture.center.outcome(of: create) == .applied)
        let discarded = await fixture.center.makeDraft()
        let photo = try await fixture.center.addPhoto(Data(count: 8), contentType: "image/jpeg", to: discarded.id)
        #expect(await ListingCenterPhotoTests.uploaded(photo.id, in: discarded.id, of: fixture.center))
        await fixture.center.discardDraft(discarded.id)
        #expect(await eventually { await fixture.center.snapshot.writes.isEmpty })

        let category = "listings"
        expectEntry(.info, category, "Started the draft \(token(draft.id))")
        expectEntry(.debug, category, "Kept the draft \(token(draft.id))")
        expectEntry(.info, category, "The draft \(token(draft.id)) wasn't sent: it has 1 problems")
        expectEntry(.info, category, "Added a photo to the draft \(token(draft.id))")
        expectEntry(.warning, category, "Refused a photo of 64 bytes for the draft \(token(draft.id)): over 16")
        expectEntry(.info, category, "Queued the photo upload")
        expectEntry(.info, "listings.writes", "Sent the photo upload")
        expectEntry(.info, category, "Queued the create \(token(create))")
        expectEntry(.info, category, "The create \(token(create)) waits for its photos to upload")
        expectEntry(.info, category, "The create \(token(create)) waited for its photos: it goes")
        expectEntry(.info, "listings.writes", "Sent the create \(token(create)): done")
        expectEntry(.info, category, "Applied the photo delete")
        expectEntry(.info, category, "Applied the create \(token(create))")
        expectEntry(.info, category, "Discarded the draft \(token(discarded.id))")
        expectNothingPersonal()
    }

    @Test("Moves, searches and reports log their kind and redacted identifier, and how each ended")
    func changes() async throws {
        let own = Self.ownBicycle
        let fixture = makeFixture(listings: [own])
        try await fixture.start()
        await fixture.service.hold(.apply)
        let pause = try await fixture.center.apply(.pause, to: own.id)
        let resume = try await fixture.center.apply(.resume, to: own.id)
        #expect(await fixture.center.cancel(resume))
        await fixture.service.release(.apply)
        #expect(await fixture.center.outcome(of: pause) == .applied)
        await fixture.service.setError(.conflict, for: .apply)
        let refused = try await fixture.center.apply(.resume, to: own.id)
        #expect(await fixture.center.outcome(of: refused) == .failed(.conflict))

        let saved = try await fixture.center.saveSearch(Personal.search)
        #expect(await fixture.center.outcome(of: saved) == .applied)
        let viewed = try await fixture.center.markViewed(Personal.search.id)
        #expect(await fixture.center.outcome(of: viewed) == .applied)
        let deleted = try await fixture.center.deleteSearch(Personal.search.id)
        #expect(await fixture.center.outcome(of: deleted) == .applied)
        let report = ListingReport(listingID: own.id, reasonID: "zebra-reason", details: Personal.reportDetails)
        let reported = try await fixture.center.report(report)
        #expect(await fixture.center.outcome(of: reported) == .applied)
        await fixture.center.retry()

        let category = "listings"
        expectEntry(.info, category, "Took back the move resume \(token(resume))")
        expectEntry(.warning, "listings.writes", "Sent the move resume \(token(refused)): refused")
        expectEntry(.warning, category, "The move resume \(token(refused)) failed")
        expectEntry(.info, category, "Applied the saved search \(token(saved))")
        expectEntry(.info, category, "Applied the saved search view \(token(viewed))")
        expectEntry(.info, category, "Applied the saved search delete \(token(deleted))")
        expectEntry(.info, category, "Applied the report \(token(reported))")
        expectEntry(.info, category, "Trying the changes on their way at once")
        expectNothingPersonal()
    }
}

// MARK: - Offers, saved listings, time and the wipe

extension LogCoverageTests {
    @Test("Offers, saved listings, the moves time makes and a wipe log states and counts, never an amount")
    func offersTimeAndWipe() async throws {
        let listing = Self.ownBicycle
        let fixture = makeFixture(account: Samples.buyer, listings: [listing])
        try await fixture.start()
        let made = try await fixture.center.makeOffer(Personal.amount, on: listing.id)
        #expect(await fixture.center.outcome(of: made) == .applied)
        let offer = try #require(await fixture.center.snapshot.offers.first)
        let counter = ListingOffer.Step.respond(offer.id, .counter(Personal.amount + 1))
        _ = try await fixture.center.receive(counter, from: Samples.seller, at: Samples.now)
        _ = try await fixture.center.receive(counter, from: Samples.seller, at: Samples.now)
        await #expect(throws: ListingsError.self) {
            try await fixture.center.receive(counter, from: Samples.stranger, at: Samples.now)
        }
        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.center.receive(.respond(offer.id, .accept), from: Samples.buyer, at: Samples.hour(-1))
        }
        await fixture.service.setError(.notAllowed, for: .setSaved)
        let save = try await fixture.center.setSaved(true, for: listing.id)
        #expect(await fixture.center.outcome(of: save) == .failed(.notAllowed))
        _ = try await fixture.center.listing(listing.id)
        #expect(await eventually { fixture.clock.pendingWaits.contains(.seconds(86_400)) })
        fixture.clock.advance(by: .seconds(86_400))
        #expect(await eventually { await fixture.center.snapshot.viewedListings.first?.state == .expired })
        var registry = Registry()
        fixture.center.register(into: &registry)
        try await fixture.center.removeAll()

        let category = "listings"
        expectEntry(.info, category, "Queued the offer \(token(made))")
        expectEntry(.info, category, "Applied the offer \(token(made))")
        expectEntry(.info, category, "The offer \(token(offer.id)) is countered after a step from a conversation")
        expectEntry(.debug, category, "The offer \(token(offer.id)) has the step already: nothing to do")
        expectEntry(.warning, category, "A step of the offer \(token(offer.id)) from a conversation was refused")
        expectEntry(.warning, category, "The saved listing \(token(save)) failed")
        expectEntry(.info, category, "Time moved 1 listings and 0 offers, and ended 0 allowances")
        expectEntry(.debug, category, "Added the step that removes everything to the registry")
        expectEntry(.notice, category, "Removed everything it held")
        expectNothingPersonal()
    }
}

// MARK: - Saved-search alerts

extension LogCoverageTests {
    @Test("A check of the saved searches logs how many are due and how many are new, never a query or a name")
    func savedSearchAlerts() async throws {
        var search = Personal.search
        search.query.text = "zebra"
        search.alerts = .asTheyCome
        var listing = ListingCenterAlertTests.pending("listing-1")
        listing.content = Personal.content
        let fixture = makeFixture(account: Samples.buyer, listings: [listing], savedSearches: [search])
        try await fixture.start()
        await fixture.service.setError(.serverUnavailable, for: .search)
        #expect(await ListingCenterAlertTests.check(fixture.center).isEmpty)
        await fixture.service.setError(nil, for: .search)
        #expect(await ListingCenterAlertTests.check(fixture.center).isEmpty)
        fixture.clock.advance(by: .seconds(60))
        try await ListingCenterAlertTests.approve("listing-1", in: fixture)
        #expect(await ListingCenterAlertTests.check(fixture.center).count == 1)

        let category = "listings"
        expectEntry(.info, category, "Checking 1 of 1 saved searches for new listings")
        expectEntry(.warning, category, "Couldn't check the saved search \(token(search.id)) for new listings")
        expectEntry(.debug, category, "The saved search \(token(search.id)) has no new listings")
        expectEntry(.info, category, "The saved search \(token(search.id)) has 1 new listings")
        expectNothingPersonal()
    }
}

// MARK: - The catalogue, packages and refreshes

extension LogCoverageTests {
    @Test("Options, a package redeemed and a refresh read again log counts and the order's key, never a payment proof")
    func catalogueAndPackages() async throws {
        let pack = ListingCenterCatalogueTests.listingsPack
        let fixture = CenterFixture(packages: [pack], readsLate: true, log: log)
        try await fixture.start()
        let center = fixture.center
        let road: [ListingAttribute.Key: AttributeValue] = [BicycleSchema.kind: .choice(["road"])]
        _ = try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: road)
        await fixture.service.setError(.serverUnavailable, for: .options)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await center.options(for: BicycleSchema.model, in: Samples.bicycles, given: [:])
        }
        let order = PackageOrder(packageID: pack.id, paymentProof: "zebra-proof", key: ListingWrite.ID())
        _ = try await center.redeem(order)
        await fixture.service.setError(.notAllowed, for: .redeem)
        await #expect(throws: ListingsError.notAllowed) { try await center.redeem(order) }

        let draft = try await fixture.draft(Personal.content)
        await fixture.late.delayReads()
        async let refreshed = center.refresh([.ownListings])
        #expect(await eventually { await fixture.late.waitingCount == 1 })
        let write = try await center.submit(draft.id)
        #expect(await center.outcome(of: write) == .applied)
        await fixture.late.deliver()
        #expect(await refreshed.isEmpty)

        let category = "listings"
        expectEntry(.debug, category, "Loaded 0 options of an attribute")
        expectEntry(.warning, category, "Couldn't load the options of an attribute")
        expectEntry(.info, category, "Redeemed the package order \(token(order.key)): 1 allowances")
        expectEntry(.warning, category, "Couldn't redeem the package order \(token(order.key))")
        expectEntry(.debug, category, "The ownListings changed while read: reading them again")
        expectEntry(.debug, category, "A listing posted or renewed used an allowance: reading the allowances again")
        expectNothingPersonal()
    }
}

// MARK: - What doesn't log

extension LogCoverageTests {
    @Test("Every public type either logs under its category, or is listed as silent with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        let declared = try PublicTypes.declared(inKit: "NamusKitListings")
        let logging = Set(LogCoverage.categories.keys)
        let silent = Set(LogCoverage.silentTypes.keys)
        #expect(logging.isDisjoint(with: silent))
        #expect(declared == logging.union(silent))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
        for category in LogCoverage.allCategories.subtracting(["sync", "media.photos"]) {
            #expect(category.wholeMatch(of: /listings(\.[a-z]+(-[a-z]+)*)?/) != nil, "\(category)")
        }
    }
}

/// What this kit's logging covers: the public types that log, by category, and those that don't, each with its reason.
enum LogCoverage {
    /// The public types that log, and the category each writes under.
    static let categories: [String: String] = [
        "ListingCenter": "listings",
        "AreaListingService": "listings.area"
    ]

    /// Every category the kit's logs hold: a centre's own, its sends', its outbox's, which Sync names, an area
    /// service's, and its photo processor's, which Media names.
    static let allCategories: Set<String> = ["listings", "listings.writes", "listings.area", "sync", "media.photos"]

    /// The public types that don't log, and why.
    static let silentTypes: [String: String] = [
        "InMemoryListingService": "A stand-in for tests and previews: the centre logs what it asks of it.",
        "ListingService": "A protocol: the seam the centre logs its calls through; an adapter logs its transport.",
        "SavedListingsSync": "A protocol: the area service logs its calls through it; an adapter logs its transport.",
        "ListingsSnapshot": "A value: what the centre holds, which it logs by its counts.",
        "ListingsError": "A value: the error this kit throws, which the centre logs by its case alone.",
        "ListingWrite": "A value: a change, which the centre logs by its kind and redacted identifier.",
        "ListingDraft": "A value whose content is the person's: the centre logs its identifier, redacted.",
        "Listing": "A value whose content is the person's: the centre logs its identifier, redacted, and its state.",
        "ListingContent": "A value: what a listing says, which is never logged.",
        "ListingOffer": "A value: the centre logs its identifier, redacted, and its state, never an amount.",
        "ListingQuery": "A value: what the person searches for, which is never logged.",
        "SavedSearch": "A value whose name and query are the person's: the centre logs its identifier, redacted.",
        "SavedListing": "A value: the centre logs its listing's identifier, redacted.",
        "ListingReport": "A value whose details are the person's: the centre logs only that a report went.",
        "ListingResults": "A value.",
        "ListingCategory": "A value: the centre logs how many categories it holds.",
        "CategoryTree": "A value: the centre logs how many categories it holds.",
        "ListingIndexing": "A value: its topics and labels are pure, and the adapter that sends them logs their count.",
        "ListingSchema": "A value: its checks return problems, which the centre logs by their count.",
        "ListingAttribute": "A value.",
        "AttributeValue": "A value: what the person chose, which is never logged.",
        "ListingField": "A value.",
        "ListingProblem": "A value: the centre logs how many problems a draft has.",
        "ListingLifecycle": "A value: the rules the centre applies, logging a move outside them.",
        "ListingPackage": "A value.",
        "PackageOrder": "A value holding a payment proof, which is never kept or logged.",
        "Allowance": "A value: the centre logs how many allowances end.",
        "AllowanceLedger": "A value: its choice is pure, and the centre logs what it queues.",
        "ListingModeration": "A value whose decision's reasons are the operator's words, which are never logged.",
        "SavedSearchSchedule": "A value: its answer is pure, and the centre logs how many searches are due.",
        "SavedSearchAlert": "A value whose search and listings are the person's: the centre logs their count."
    ]
}
