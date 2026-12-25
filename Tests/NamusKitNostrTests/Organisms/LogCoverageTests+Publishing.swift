import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// What a pool logs as it publishes under a plan: each verdict at its level, with the relays' codes only, the events it
/// doesn't send, and the relay information it keeps to.
extension LogCoverageTests {
    /// A pool of one relay on a scripted server, logging to the test's log, its date at ``fixedNow``. It keeps no
    /// health, so a relay's refusal never leaves it out of the next publish.
    private func loggedPool(
        _ url: URL = relayURL,
        information: RelayInformationFetcher? = nil
    ) -> (relay: RelayHarness, pool: RelayPool) {
        let relay = RelayHarness(url: url)
        let pool = RelayPool(
            relays: [relay.relay],
            information: information,
            health: nil,
            clock: ManualClock(),
            now: { fixedNow },
            log: log
        )
        return (relay, pool)
    }

    /// A plan whose relay holds events for review.
    private static let reviewing = PublishPlan(
        heldAnswer: RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")
    )

    /// Publishes `event` under ``reviewing`` on the open `socket`, which answers with OK `accepted` and `message`.
    private func publish(
        _ event: Event,
        to pool: RelayPool,
        on socket: ScriptedSocket,
        accepted: Bool,
        _ message: String
    ) async throws {
        let publishing = Task { await pool.publish(event, plan: Self.reviewing) }
        _ = try await socket.nextClientMessage()
        socket.deliver(.eventResult(eventID: event.id, isAccepted: accepted, reason: RelayReason(message)))
        _ = await publishing.value
    }

    @Test func aPoolLogsEachVerdictOfAPlanAtItsLevel() async throws {
        let (relay, pool) = loggedPool()
        await pool.start()
        let socket = try await relay.server.nextSocket()
        socket.accept()
        await relay.relay.waitUntil { $0 == .open }
        let accepted = try makeEvent("alice's first words")
        let held = try makeEvent("alice's second words")
        let limited = try makeEvent("alice's third words")
        let refused = try makeEvent("alice's fourth words")

        try await publish(accepted, to: pool, on: socket, accepted: true, "")
        try await publish(held, to: pool, on: socket, accepted: false, "restricted: held for alice")
        try await publish(refused, to: pool, on: socket, accepted: false, "blocked: alice is banned")
        // Last: a refusal as too many holds the relay's writes for the wait it asks.
        try await publish(limited, to: pool, on: socket, accepted: false, "rate-limited: alice [r retry=2]")

        let category = "nostr.pool"
        expectEntry(.info, category, "Published \(token(accepted)) under its plan to 1 relay(s), 1 accepting: accepted")
        expectEntry(.notice, category, "\(token(held)) under its plan to 1 relay(s), 0 accepting: held (restricted)")
        expectEntry(.warning, category, "\(token(limited)) under its plan to 1 relay(s), 0 accepting: retry after 2.0")
        expectEntry(.error, category, "\(token(refused)) under its plan to 1 relay(s), 0 accepting: refused (blocked)")
        expectNothingPersonal(revealing: [accepted, held, limited, refused])
    }

    @Test func aPoolLogsTheEventsItDoesntSend() async throws {
        let (_, pool) = loggedPool()
        let expired = try makeEvent("alice's late words", tags: [.expiration(fixedNow.addingTimeInterval(-1))])
        let elsewhere = try #require(URL(string: "wss://alice.example.net"))

        _ = await pool.publish(expired, plan: PublishPlan())
        _ = await pool.publish(expired, plan: PublishPlan(relays: [elsewhere]))

        let category = "nostr.pool"
        expectEntry(.warning, category, "\(token(expired)) to any of its 1 relay(s): refused locally (expired)")
        expectEntry(.warning, category, "Didn't publish \(token(expired)): its plan names no relay of the pool")
        expectNothingPersonal(revealing: [expired])
    }

    @Test func aPoolLogsThatItKeepsToARelaysPublishedLimits() async throws {
        let server = StubServer { _ in .text("{}", headers: ["Content-Type": "application/nostr+json"]) }
        let fetcher = RelayInformationFetcher(route: server.makeRoute(), clock: ManualClock(), now: { fixedNow })
        let url = try #require(URL(string: "wss://\(server.host)/"))
        let (_, pool) = loggedPool(url, information: fetcher)

        _ = await pool.information(for: url)

        expectEntry(.debug, "nostr.pool", "Keeping to \(token(url))'s published limits")
        expectNothingPersonal()
    }
}
