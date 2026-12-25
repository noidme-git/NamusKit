import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a relay's health logs under "nostr.health", each rest, pause and recovery with the relay's URL redacted, where
/// its pool logs, and what a pool logs of the relays it leaves out for their health.
extension LogCoverageTests {
    @Test func aRelaysHealthLogsEachRestPauseAndRecovery() async {
        let clock = ManualClock()
        let health = RelayHealth(clock: clock, now: { fixedNow }, log: log)
        for _ in 0..<3 {
            await health.record(.failure, from: relayURL)
        }
        await health.recordConnection(.opened(latency: .milliseconds(90)), at: relayURL)
        await health.recordConnection(.brokenAnswer, at: otherRelayURL)
        await health.record(.refusal(.blocked), from: relayURL)
        await health.setExempt([otherRelayURL])

        let category = "nostr.health"
        let relay = token(relayURL)
        expectEntry(.warning, category, "Resting \(relay) for 60.0 seconds after 3 failure(s) in a row")
        expectEntry(.debug, category, "\(relay) answers again: its rests start over")
        expectEntry(
            .warning,
            category,
            "Resting \(token(otherRelayURL)) for 21600.0 seconds: it answered, but not as a relay"
        )
        expectEntry(.warning, category, "Paused writes to \(relay) for 900.0 seconds: blocked")
        expectEntry(.notice, category, "1 relay(s) are exempt")
        expectNothingPersonal()
    }

    @Test func aPoolLogsTheRelaysItLeavesOutForTheirHealth() async throws {
        let harness = LoggedPool(log: log, health: RelayHealthPolicy())
        let sockets = try await harness.open()
        let pool = harness.pool
        var events: [Event] = []
        for index in 0..<3 {
            let event = try makeEvent("alice's words \(index)")
            events.append(event)
            let publishing = Task { await pool.publish(event, plan: PublishPlan()) }
            for socket in sockets {
                _ = try await socket.nextClientMessage()
            }
            sockets[0].deliver(.eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("error: alice")))
            sockets[1].acknowledge(event)
            _ = await publishing.value
        }
        let held = try makeEvent("alice's held words")
        let publishing = Task { await pool.publish(held, plan: PublishPlan()) }
        _ = try await sockets[1].nextClientMessage()
        sockets[1].acknowledge(held)
        _ = await publishing.value
        let subscription = try await pool.subscribe(to: [Filter()], id: "alice-inbox")
        await pool.unsubscribe(subscription)

        expectEntry(.warning, "nostr.health", "Resting \(token(relayURL)) for 60.0 seconds after 3 failure(s) in a row")
        let category = "nostr.pool"
        expectEntry(.debug, category, "Deferred \(token(held)) at 1 relay(s) for their health")
        expectEntry(
            .debug, category, "Not waiting for the stored events of 1 resting relay(s) on \(token("alice-inbox"))"
        )
        expectNothingPersonal(revealing: events + [held])
    }
}
