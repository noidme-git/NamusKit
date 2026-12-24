import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// How the in-memory relay takes expiry (NIP-40), on the date the test moves: it refuses an event that has expired,
/// and stops serving one at its expiry.
extension InMemoryRelayTests {
    @Test(arguments: [0, -60])
    func anEventThatHasExpiredIsRefused(expiringAfter seconds: Int) async throws {
        let expired = try event(tags: [.expiration(clock.date.addingTimeInterval(Double(seconds)))], after: -120)

        #expect(await publish(expired) == .refused(RelayReason("invalid: event expired")))
        #expect(await relay.storedEvents.isEmpty)
    }

    @Test func anEventIsServedUntilItsExpiryAndNotFromThen() async throws {
        let offer = try event("until noon", tags: [.expiration(clock.date.addingTimeInterval(60))])
        #expect(await publish(offer) == .accepted(RelayReason("")))

        clock.advance(by: .seconds(59))
        #expect(await relay.storedEvents == [offer])
        #expect(try await stored() == [offer])

        clock.advance(by: .seconds(1))
        #expect(await relay.storedEvents.isEmpty)
        #expect(try await stored().isEmpty)
        #expect(await publish(offer) == .refused(RelayReason("invalid: event expired")))
    }

    @Test func aVersionThatExpiredGivesWayToAnOlderOne() async throws {
        let older = try listing("bike", "older", after: 0)
        let expiry = Event.Tag.expiration(clock.date.addingTimeInterval(60))
        let newer = try event("newer", kind: .classifiedListing, tags: [.identifier("bike"), expiry], after: 10)
        _ = await publish(newer)

        clock.advance(by: .seconds(60))

        #expect(await publish(older) == .accepted(RelayReason("")))
        #expect(await relay.storedEvents == [older])
    }
}
