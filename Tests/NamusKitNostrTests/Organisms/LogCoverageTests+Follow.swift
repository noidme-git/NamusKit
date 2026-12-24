import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay logs as it drops events that have expired: IDs redacted.
extension LogCoverageTests {
    @Test func aRelayLogsTheExpiredEventsItDrops() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        _ = try await socket.nextClientMessage()
        let expired = try makeEvent("alice's offer", tags: [.expiration(fixedNow.addingTimeInterval(-60))])

        socket.deliver(.event(subscriptionID: "alice-inbox", expired))
        socket.deliver(.endOfStoredEvents(subscriptionID: "alice-inbox"))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .endOfStoredEvents)

        let dropped = "Dropped \(token(expired)) on \(token("alice-inbox")): it had expired as it came"
        expectEntry(.debug, "nostr.relay", dropped)
        expectNothingPersonal(revealing: [expired])
    }
}
