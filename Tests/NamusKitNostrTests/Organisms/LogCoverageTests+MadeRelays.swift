import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a pool logs as it makes a relay it has none for, for one publish: how many, never a URL.
extension LogCoverageTests {
    @Test func aPoolLogsHowManyRelaysItMakesForAPublish() async throws {
        let dropped = RelayHarness(url: otherRelayURL)
        let pool = RelayPool(
            makeRelay: { [relay = dropped.relay] _ in relay }, clock: ManualClock(), now: { fixedNow }, log: log
        )
        let event = try makeEvent("alice's words")

        let publishing = Task { await pool.publish(event, plan: PublishPlan(relays: [otherRelayURL])) }
        let socket = try await dropped.server.nextSocket()
        socket.accept()
        _ = try await socket.nextClientMessage()
        socket.acknowledge(event)
        _ = await publishing.value

        expectEntry(.notice, "nostr.pool", "Making 1 relay(s) the pool has none for, for one publish")
        expectNoLookupShown(under: "nostr.pool", hiding: ["relay.example.org", event.id.hexEncodedString()])
    }
}
