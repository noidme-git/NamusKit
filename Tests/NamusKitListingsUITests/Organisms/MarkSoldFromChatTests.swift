import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
@testable import NamusKitUI
import Testing

/// The owner's moves on the card pinned over a conversation about their listing: Mark as Sold closes it through the
/// centre as a deal done with the other person, queued while the backend can't be reached, and a move the backend
/// refuses is said once and offered again. It drives a started centre over the in-memory service, so it sits with the
/// organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MarkSoldFromChatTests {
    let clock = ManualClock(startDate: Samples.now)
    let service: InMemoryListingService
    let center: ListingCenter
    let actions: ListingConversationActions

    init() async throws {
        try await self.init(account: Samples.seller)
    }

    /// The actions on the bicycle, in a conversation with the buyer, for `account`'s centre.
    init(account: PersonID, log: Log = .disabled) async throws {
        let clock = clock
        service = InMemoryListingService(
            account: account, categories: [Samples.category], listings: [Samples.bicycle()], now: { clock.date }
        )
        center = ListingCenter(
            service: service, account: account, store: InMemoryFileStore(), locale: Locale(identifier: "en_US_POSIX"),
            timeZone: .gmt, clock: clock, now: { clock.date }
        )
        try await center.start()
        await center.refresh([.ownListings])
        actions = ListingConversationActions(
            center: center, listingID: Samples.bicycle().id, counterparty: Samples.buyer, now: { clock.date }, log: log
        )
    }

    /// The bicycle as the centre holds it among the person's own listings.
    func ownBicycle() async -> Listing? {
        await center.snapshot.ownListings.first { $0.id == Samples.bicycle().id }
    }

    @Test("The owner's card offers Mark as Sold while the listing is live")
    func ownerIsOffered() async {
        #expect(await eventually { actions.moves == [.close] })
        #expect(actions.menuItems.map(\.id) == ["listing-move.close"])
    }

    @Test("Someone else's listing offers them no moves")
    func buyerIsOfferedNone() async throws {
        let buyers = try await MarkSoldFromChatTests(account: Samples.buyer)
        #expect(await eventually { await buyers.center.snapshot.ownListings.isEmpty })
        #expect(buyers.actions.moves.isEmpty)
        #expect(buyers.actions.menuItems.isEmpty)
    }

    @Test("Mark as Sold closes the listing as a deal done with the other person, dated now")
    func marksSold() async throws {
        #expect(await eventually { actions.moves == [.close] })
        let write = try #require(await actions.perform(.close))
        #expect(await center.outcome(of: write) == .applied)
        let sold = try #require(await ownBicycle())
        #expect(sold.state == .closed)
        let closing = Listing.Closing(outcome: .completed, counterparty: Samples.buyer, closedDate: Samples.now)
        #expect(sold.closing == closing)
        #expect(await eventually { actions.moves.isEmpty })
        #expect(actions.failure == nil)
    }

    @Test("A double tap on the menu's Mark as Sold closes the listing once, and nothing is said to have gone wrong")
    func doubleTap() async throws {
        #expect(await eventually { actions.menuItems.map(\.id) == ["listing-move.close"] })
        let markSold = try #require(actions.menuItems.first)
        markSold.perform()
        markSold.perform()
        #expect(await eventually { await ownBicycle()?.state == .closed })
        #expect(await service.requests.filter { $0.kind == .apply }.count == 1)
        #expect(actions.failure == nil)
    }

    @Test("Offline, Mark as Sold waits in the queue, isn't offered twice, and closes once the backend is back")
    func queuedOffline() async throws {
        #expect(await eventually { actions.moves == [.close] })
        await service.setError(.networkUnavailable, for: .apply)
        let write = try #require(await actions.perform(.close))
        #expect(await eventually {
            await center.snapshot.writes.contains { $0.id == write && [.waiting, .sending].contains($0.state) }
        })
        #expect(await eventually { actions.moves.isEmpty })
        #expect(await ownBicycle()?.state == .live)
        #expect(actions.failure == nil)

        await service.setError(nil, for: .apply)
        await center.retry()
        #expect(await center.outcome(of: write) == .applied)
        #expect(await ownBicycle()?.closing?.counterparty == Samples.buyer)
        #expect(actions.failure == nil)
    }

    @Test("A move the backend refuses is said once, by its move and why, and is offered again")
    func refused() async throws {
        #expect(await eventually { actions.moves == [.close] })
        await service.setError(.notAllowed, for: .apply)
        _ = await actions.perform(.close)
        #expect(await eventually { actions.failure != nil })
        #expect(actions.failure?.move == .close)
        #expect(actions.failure?.error == .notAllowed)
        #expect(await eventually { actions.moves == [.close] })
        #expect(await ownBicycle()?.state == .live)
    }

    @Test("A move the listing doesn't allow now sends nothing and says so")
    func notAllowedNow() async throws {
        #expect(await eventually { actions.moves == [.close] })
        #expect(await actions.perform(.resume) == nil)
        #expect(actions.failure?.move == .resume)
        #expect(actions.failure?.error == .notAllowed)
        #expect(await service.requests.contains { $0.kind == .apply } == false)
    }

    @Test("An app that offers more moves gets those the listing allows, in its order")
    func moreMoves() async throws {
        let more = ListingConversationActions(
            center: center, listingID: Samples.bicycle().id, counterparty: Samples.buyer, moves: [.close, .pause]
        )
        #expect(await eventually { more.moves == [.close, .pause] })
        #expect(more.menuItems.map(\.id) == ["listing-move.close", "listing-move.pause"])
    }
}
