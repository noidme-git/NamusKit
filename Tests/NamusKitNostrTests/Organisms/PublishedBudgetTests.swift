import Foundation
import NamusKitAPI
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// How a pool paces its writes to each relay (CL4): at its plan's priority.
@Suite(.timeLimit(.minutes(1)))
struct PublishedBudgetTests {
    /// Publishes `count` events named `name` under `plan`, each in its own task, and returns the tasks.
    func publish(
        _ count: Int,
        named name: String = "bulk",
        under plan: PublishPlan,
        to pool: RelayPool
    ) throws -> [Task<PublishResult, Never>] {
        try (0..<count).map { index in
            let event = try makeEvent("\(name) \(index)")
            return Task { await pool.publish(event, plan: plan) }
        }
    }

    /// The events sent on `socket` so far, in order.
    func sentEvents(on socket: ScriptedSocket) throws -> [Event] {
        try socket.sentMessages.compactMap { message in
            guard case .text(let text) = message, case .event(let event) = try ClientMessage(parsing: text) else {
                return nil
            }
            return event
        }
    }

    /// Returns once `clock` has a write waiting for its budget to refill, a wait shorter than a publish's timeout, or
    /// once `socket` has been sent more than `count` messages, as it shouldn't.
    func waitForAPacedWrite(on clock: ManualClock, orMoreThan count: Int, on socket: ScriptedSocket) async {
        await waitUntil { clock.pendingWaits.contains { $0 < .seconds(10) } || socket.sentMessages.count > count }
    }

    // MARK: The plan's priority

    @Test func aPlansPriorityReachesEachRelaysWrite() async throws {
        let harness = PlanHarness([relayURL])
        let socket = try #require(try await harness.open().first)
        _ = try publish(20, under: PublishPlan(priority: .low), to: harness.pool)
        await waitUntil { socket.sentMessages.count >= 20 }

        // With 10 left, a low write waits for a refill while an urgent one goes.
        _ = try publish(1, named: "waits", under: PublishPlan(priority: .low), to: harness.pool)
        await waitForAPacedWrite(on: harness.relays[0].clock, orMoreThan: 20, on: socket)
        #expect(socket.sentMessages.count == 20)
        let typed = try makeEvent("just typed")
        let publishing = Task { await harness.pool.publish(typed, plan: PublishPlan(priority: .high)) }

        await waitUntil { socket.sentMessages.count >= 21 }
        #expect(try sentEvents(on: socket).last == typed)
        socket.acknowledge(typed)
        #expect(await publishing.value.verdict == .accepted)
        #expect(socket.sentMessages.count == 21)
        await harness.pool.stop()
    }
}
