import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import Testing

/// Changes go through the outbox: sent once, tried again while the backend can't be reached, failed when it refuses,
/// one thing's changes in the order they were made, and taken back while the backend doesn't have them.
@Suite(.timeLimit(.minutes(1)))
struct ListingCenterWritesTests {
    // MARK: Sending

    @Test("Offline, a change waits, and is applied once when the backend is back and the backoff passes")
    func offline() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await fixture.service.setError(.networkUnavailable, for: .create)
        let draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)
        #expect(await eventually { await fixture.service.requests.count { $0.kind == .create } == 1 })
        #expect(await eventually { fixture.clock.pendingWaits.first.map { $0 <= .seconds(1) } ?? false })
        #expect(await eventually { await fixture.center.snapshot.write(for: .draft(draft.id))?.state == .waiting })

        await fixture.service.setError(nil, for: .create)
        fixture.clock.advance(by: .seconds(1))
        #expect(await fixture.center.outcome(of: write) == .applied)
        #expect(await fixture.service.requests.count { $0.kind == .create } == 2)
        #expect(await fixture.service.listings.count == 1)
        #expect(await fixture.center.snapshot.ownListings.count == 1)
    }

    @Test("A change the backend slows down waits out the time it asks, then is applied")
    func rateLimited() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        await fixture.service.setError(.rateLimited(retryAfter: .seconds(30)), for: .create)
        let draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)
        #expect(await eventually { fixture.clock.pendingWaits.contains(.seconds(30)) })
        #expect(await eventually { await fixture.center.snapshot.write(for: .draft(draft.id))?.state == .waiting })

        await fixture.service.setError(nil, for: .create)
        fixture.clock.advance(by: .seconds(30))
        #expect(await fixture.center.outcome(of: write) == .applied)
        #expect(await fixture.service.requests.count { $0.kind == .create } == 2)
    }

    @Test("A change the backend refuses fails, a refused draft keeps the reason, and editing it clears the reason")
    func refused() async throws {
        let fixture = CenterFixture()
        try await fixture.start()
        let refusal = ListingsError.invalid([ListingProblem(.title, .rejected(code: "wording", message: nil))])
        await fixture.service.setError(refusal, for: .create)
        var draft = try await fixture.draft()
        let write = try await fixture.center.submit(draft.id)

        #expect(await fixture.center.outcome(of: write) == .failed(refusal))
        let snapshot = await fixture.center.snapshot
        #expect(snapshot.drafts.first?.refusal == refusal)
        #expect(snapshot.write(for: .draft(draft.id))?.state == .failed(refusal))
        #expect(snapshot.ownListings.isEmpty)

        draft.content.title = "Road bicycle, new wording"
        try await fixture.center.saveDraft(draft)
        #expect(await fixture.center.snapshot.drafts.first?.refusal == nil)
    }

    @Test("A pause, then a resume, of one listing go in that order")
    func orderKept() async throws {
        let listing = Samples.bicycle()
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        await fixture.service.hold(.apply)
        let pause = try await fixture.center.apply(.pause, to: listing.id)
        let moves = await fixture.center.ownerMoves(for: listing.id)
        #expect(moves.contains(.resume) && !moves.contains(.pause))
        let resume = try await fixture.center.apply(.resume, to: listing.id)

        await fixture.service.release(.apply)
        #expect(await fixture.center.outcome(of: resume) == .applied)
        #expect(await fixture.center.outcome(of: pause) == .applied)
        #expect(await fixture.service.requests.filter { $0.kind == .apply } == [
            .apply(.pause, to: listing.id, key: pause), .apply(.resume, to: listing.id, key: resume)
        ])
        #expect(await fixture.center.snapshot.ownListings.first?.state == .live)
    }

    @Test("A move the listing's state doesn't allow, closing a draft among them, is refused at once")
    func moveNotAllowed() async throws {
        let draft = Samples.bicycle(state: .draft)
        let fixture = CenterFixture(listings: [draft])
        try await fixture.start()
        await #expect(throws: ListingsError.notAllowed) { try await fixture.center.apply(.close, to: draft.id) }
        await #expect(throws: ListingsError.notAllowed) { try await fixture.center.apply(.edit, to: draft.id) }
        await #expect(throws: ListingsError.notFound) { try await fixture.center.apply(.pause, to: .sample("bike-9")) }
        #expect(await fixture.center.snapshot.writes.isEmpty)
    }

    @Test("A change not sent yet is taken back; one the backend has isn't")
    func cancel() async throws {
        let listing = Samples.bicycle()
        let fixture = CenterFixture(listings: [listing])
        try await fixture.start()
        await fixture.service.hold(.apply)
        let pause = try await fixture.center.apply(.pause, to: listing.id)
        #expect(await eventually { await fixture.service.requests.contains { $0.kind == .apply } })
        let close = try await fixture.center.apply(.close, to: listing.id)

        #expect(await fixture.center.cancel(close))
        #expect(await fixture.center.cancel(pause) == false)
        #expect(await fixture.center.outcome(of: close) == nil)
        await fixture.service.release(.apply)
        #expect(await fixture.center.outcome(of: pause) == .applied)
        #expect(await fixture.center.cancel(pause) == false)
        #expect(await fixture.service.requests.filter { $0.kind == .apply } == [
            .apply(.pause, to: listing.id, key: pause)
        ])
        #expect(await fixture.center.snapshot.ownListings.first?.state == .paused)
    }

    // MARK: Offers

    @Test("An offer is sent and kept, and a second one on the listing is refused while the first is on its way")
    func makeOffer() async throws {
        let fixture = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        try await fixture.start()
        _ = try await fixture.center.listing(Samples.bicycle().id)
        await fixture.service.hold(.send)
        let write = try await fixture.center.makeOffer(400, on: Samples.bicycle().id)
        await #expect(throws: ListingsError.limitReached) {
            try await fixture.center.makeOffer(410, on: Samples.bicycle().id)
        }
        await #expect(throws: ListingsError.invalidAmount) {
            try await fixture.center.makeOffer(0, on: Samples.bicycle().id)
        }

        await fixture.service.release(.send)
        #expect(await fixture.center.outcome(of: write) == .applied)
        let offer = try #require(await fixture.center.snapshot.offers.first)
        #expect(offer.state == .made)
        #expect(offer.latest.amount == 400)
        #expect(offer.buyer == Samples.buyer)
    }

    @Test("An answer goes through the negotiation, against the offer once the answers on their way land")
    func respond() async throws {
        let fixture = CenterFixture(account: Samples.buyer, listings: [Samples.bicycle()])
        try await fixture.start()
        let make = try await fixture.center.makeOffer(400, on: Samples.bicycle().id)
        #expect(await fixture.center.outcome(of: make) == .applied)
        let offer = try #require(await fixture.center.snapshot.offers.first)

        await #expect(throws: ListingsError.notAllowed) {
            try await fixture.center.respond(to: offer.id, with: .accept)
        }
        let withdraw = try await fixture.center.respond(to: offer.id, with: .withdraw)
        #expect(await fixture.center.outcome(of: withdraw) == .applied)
        #expect(await fixture.center.snapshot.offers.first?.state == .withdrawn)
    }

    // MARK: Saved searches

    @Test("A search with the same query as one saved is a duplicate, and a new one past the limit is refused")
    func savedSearchDuplicateAndLimit() async throws {
        let query = ListingQuery(text: "Road bicycle")
        let saved = SavedSearch(name: "Bicycles", query: query, creationDate: Samples.day(-3))
        let fixture = CenterFixture(savedSearches: [saved], policy: ListingCenter.Policy(savedSearchLimit: 2))
        try await fixture.start()

        let same = SavedSearch(name: "Again", query: ListingQuery(text: "  road BICYCLE "), creationDate: Samples.now)
        await #expect(throws: ListingsError.duplicate) { try await fixture.center.saveSearch(same) }

        var renamed = saved
        renamed.name = "Road bicycles"
        let rename = try await fixture.center.saveSearch(renamed)
        let second = SavedSearch(name: "Flats", query: ListingQuery(text: "flat"), creationDate: Samples.now)
        _ = try await fixture.center.saveSearch(second)
        let third = SavedSearch(name: "Gardens", query: ListingQuery(text: "garden help"), creationDate: Samples.now)
        await #expect(throws: ListingsError.limitReached) { try await fixture.center.saveSearch(third) }

        #expect(await fixture.center.outcome(of: rename) == .applied)
        #expect(await fixture.center.snapshot.savedSearches.first { $0.id == saved.id }?.name == "Road bicycles")
    }
}
