import Foundation
import NamusKitListings
import Testing

/// A listing's state as time passes: time's expire move, applied where the lifecycle allows it.
struct ListingTimeTests {
    @Test("Live and paused listings expire once their expiration date passes", arguments: [Listing.State.live, .paused])
    func expires(state: Listing.State) {
        let listing = Samples.bicycle(state: state, expirationDate: Samples.day(1))
        #expect(listing.state(at: Samples.now) == state)
        #expect(listing.state(at: Samples.day(1)) == .expired)
        #expect(listing.state(at: Samples.day(30)) == .expired)
    }

    @Test(
        "Listings whose state doesn't expire keep it past their expiration date",
        arguments: [Listing.State.draft, .inReview, .closed, .expired, .rejected, .removed]
    )
    func keepsState(state: Listing.State) {
        #expect(Samples.bicycle(state: state, expirationDate: Samples.day(-1)).state(at: Samples.now) == state)
    }

    @Test("A listing with no expiration date never expires")
    func noExpiration() {
        #expect(Samples.bicycle().state(at: Samples.day(4_000)) == .live)
    }

    @Test("A lifecycle without paused listings expiring keeps a paused listing paused")
    func lifecycleDecides() {
        let lifecycle = ListingLifecycle.standard.removing([.init(.paused, .expire, .expired)])
        let paused = Samples.bicycle(state: .paused, expirationDate: Samples.day(-1))
        #expect(paused.state(at: Samples.now, lifecycle: lifecycle) == .paused)
        let lapsed = Samples.bicycle(expirationDate: Samples.day(-1))
        #expect(lapsed.state(at: Samples.now, lifecycle: lifecycle) == .expired)
    }

    @Test("A listing expires into the state the lifecycle's expire move leads to")
    func expiresIntoTheLifecyclesState() {
        let closesOnExpiry = ListingLifecycle.standard
            .removing([.init(.live, .expire, .expired)])
            .adding([.init(.live, .expire, .closed)])
        let listing = Samples.bicycle(expirationDate: Samples.day(-1))
        #expect(listing.state(at: Samples.now, lifecycle: closesOnExpiry) == .closed)
    }
}
