import Foundation
import NamusKitCore
@testable import NamusKitNostr
import Testing

/// What a relay logs of an event's expiry as it delivers the event: an expiration tag whose value isn't a time, once
/// for each event it delivers, with the event's ID redacted and never the tag's value.
extension LogCoverageTests {
    @Test func aRelayLogsAnExpirationItCantReadOnceForEachEventItDelivers() async throws {
        let harness = RelayHarness(log: log)
        let socket = try await harness.open()
        let subscription = try await harness.relay.subscribe(to: [Filter()], id: "alice-inbox")
        _ = try await socket.nextClientMessage()
        let unreadable = try makeEvent("alice's note", tags: [Event.Tag("expiration", ["alice-soon"])])
        let readable = try makeEvent("alice's reply", tags: [.expiration(fixedNow.addingTimeInterval(60))])
        socket.deliver(.event(subscriptionID: "alice-inbox", unreadable))
        socket.deliver(.event(subscriptionID: "alice-inbox", unreadable))
        socket.deliver(.event(subscriptionID: "alice-inbox", readable))
        var updates = subscription.makeAsyncIterator()
        #expect(await updates.next() == .event(unreadable, relay: relayURL))
        #expect(await updates.next() == .event(readable, relay: relayURL))

        let line = "Kept \(token(unreadable)) as an event that doesn't expire: its expiration isn't a time"
        expectEntry(.debug, "nostr.relay", line)
        #expect(sink.entries.filter { $0.message.contains("doesn't expire") }.count == 1)
        expectNothingPersonal(revealing: [unreadable, readable])
    }
}
