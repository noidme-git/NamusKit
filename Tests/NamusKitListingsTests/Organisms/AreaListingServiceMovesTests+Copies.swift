import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitMedia
import NamusKitPlaces
import Testing

/// A withdrawal the area makes while copies of the post elsewhere, such as a mirror's, may take it only later: the
/// move or the delete stands at once and fails as the server unavailable, and sent again with its key, whatever
/// changes came since, it sends the withdrawal on to them.
extension AreaListingServiceMovesTests {
    /// The keys of the withdrawals the area was asked to make, in order.
    static func withdrawalKeys(of area: InMemoryAreaPostService<Listing>) async -> [AreaPost<Listing>.WriteKey] {
        await area.requests.compactMap { request in
            guard case .withdraw(_, let key) = request else { return nil }
            return key
        }
    }

    @Test(
        "A pause or a close the copies are still to take stands, fails as the server unavailable, and goes again",
        arguments: [Listing.Move.pause, .close]
    )
    func withdrawingMovePendingAtTheCopies(move: Listing.Move) async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        await fixture.area.setError(.copiesPending, for: .withdraw)

        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.apply(move, to: listing.id, closing: nil, key: .sample("write-2"))
        }
        #expect(await fixture.area.posts.isEmpty)
        let state: Listing.State = move == .pause ? .paused : .closed
        #expect(try await fixture.service.ownListings(page: nil).listings.map(\.state) == [state])

        await fixture.area.setError(nil, for: .withdraw)
        let moved = try await fixture.service.apply(move, to: listing.id, closing: nil, key: .sample("write-2"))

        #expect(moved.state == state)
        let keys = await Self.withdrawalKeys(of: fixture.area)
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1, "The move sent again withdrew with its own key")
        #expect(try await fixture.service.apply(move, to: listing.id, closing: nil, key: .sample("write-2")) == moved)
        #expect(await Self.withdrawalKeys(of: fixture.area).count == 2, "Once every copy has it, it's answered")
    }

    @Test("An edit while a pause waits for the copies changes only the journal, and the pause sent again keeps it")
    func editWhilePauseWaitsForTheCopies() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        await fixture.area.setError(.copiesPending, for: .withdraw)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        }
        fixture.clock.advance(by: .seconds(60))
        let content = AreaListingFixture.content(title: "Road bicycle, new tyres")

        let edited = try await fixture.service.update(
            listing.id, in: AreaListingFixture.bicycles.id, to: content, baseRevision: nil, key: .sample("write-3")
        )

        #expect(edited.state == .paused)
        #expect(await fixture.area.posts.isEmpty, "A paused listing's edit isn't published")
        await fixture.area.setError(nil, for: .withdraw)
        let paused = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        #expect(paused.state == .paused)
        #expect(paused.content == content)
        #expect(await fixture.area.posts.isEmpty)
    }

    @Test("A listing resumed while its pause waits for the copies stays live once the pause goes again")
    func resumeWhilePauseWaitsForTheCopies() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        await fixture.area.setError(.copiesPending, for: .withdraw)
        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        }
        fixture.clock.advance(by: .seconds(60))
        let resumed = try await fixture.service.apply(.resume, to: listing.id, closing: nil, key: .sample("write-3"))
        #expect(resumed.state == .live)

        await fixture.area.setError(nil, for: .withdraw)
        let answer = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))

        #expect(answer.state == .live)
        #expect(await fixture.area.posts.count == 1, "The pause's withdrawal doesn't reach the version resumed since")
        #expect(try await fixture.service.listing(listing.id).state == .live)
    }

    @Test("A delete the copies are still to take forgets the listing, fails as the server unavailable, and goes again")
    func deletePendingAtTheCopies() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        await fixture.area.setError(.copiesPending, for: .withdraw)

        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.delete(listing.id, key: .sample("write-2"))
        }
        #expect(await fixture.area.posts.isEmpty)
        #expect(try await fixture.service.ownListings(page: nil).listings.isEmpty)

        await fixture.area.setError(nil, for: .withdraw)
        try await fixture.service.delete(listing.id, key: .sample("write-2"))
        let keys = await Self.withdrawalKeys(of: fixture.area)
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1, "The delete sent again withdrew with its own key")
    }

    @Test("A delete the copies of the post are still to take takes its photos off the host at once, and goes again")
    func deletePendingAtTheCopiesRemovesBlobs() async throws {
        let fixture = AreaPhotoFixture()
        let listing = try await fixture.posted(photos: [1, 2])
        await fixture.area.setError(.copiesPending, for: .withdraw)

        await #expect(throws: ListingsError.serverUnavailable) {
            try await fixture.service.delete(listing.id, key: .sample("write-2"))
        }

        #expect(await fixture.area.posts.isEmpty)
        #expect(await fixture.host.files.isEmpty)
        await fixture.area.setError(nil, for: .withdraw)
        try await fixture.service.delete(listing.id, key: .sample("write-2"))
        let keys = await fixture.area.requests.compactMap { request -> AreaPost<Listing>.WriteKey? in
            guard case .withdraw(_, let key) = request else { return nil }
            return key
        }
        #expect(keys.count == 2)
        #expect(Set(keys).count == 1, "The delete sent again withdrew with its own key")
    }

    @Test("A journal entry kept before entries kept withdrawals under way reads as one with none, after a relaunch")
    func entryKeptBeforeWithdrawalsUnderWayReads() async throws {
        let (fixture, listing) = try await Self.posted()
        fixture.clock.advance(by: .seconds(86_400))
        _ = try await fixture.service.apply(.pause, to: listing.id, closing: nil, key: .sample("write-2"))
        let name = try #require(try fixture.store.contentsOfDirectory(at: "area-listings/listings").first)
        let path = "area-listings/listings/\(name)"
        let bytes = try #require(try fixture.store.load(path))
        var entry = try #require(try JSONSerialization.jsonObject(with: bytes.dropFirst()) as? [String: Any])
        #expect(entry.removeValue(forKey: "withdrawalsUnderWay") != nil)
        let older = try JSONSerialization.data(withJSONObject: entry)
        try fixture.store.save(bytes.prefix(1) + older, to: path)

        let relaunched = fixture.relaunched()

        #expect(try await relaunched.ownListings(page: nil).listings.map(\.state) == [.paused])
        let resumed = try await relaunched.apply(.resume, to: listing.id, closing: nil, key: .sample("write-3"))
        #expect(resumed.state == .live)
    }
}
