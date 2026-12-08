import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitWire
import Testing

@Suite(.timeLimit(.minutes(1)))
struct LoggingTests {
    /// Everything a relay logs, at every level, while it publishes, is refused and authenticates.
    @Test func aRelaysLogNeverCarriesKeysURLsIDsOrText() async throws {
        let logs = InMemoryLogSink()
        let harness = RelayHarness(
            credentials: [alice],
            log: Log(category: "tests", sink: logs, minimumLevel: .debug)
        )
        let socket = try await harness.open()
        let event = try makeEvent("words only the reader should see")

        let publishing = Task { await harness.relay.publish(event) }
        _ = try await socket.nextClientMessage()
        let refusal = RelayReason("blocked: \(alice.publicKey.hexEncodedString()) is banned")
        socket.deliver(.eventResult(eventID: event.id, isAccepted: false, reason: refusal))
        #expect(await publishing.value == .refused(refusal))

        socket.deliver(.authenticationChallenge("challenge-1"))
        guard case .authentication(let login) = try await socket.nextClientMessage() else {
            Issue.record("Expected an authentication")
            return
        }
        socket.acknowledge(login)
        await waitUntil { await harness.relay.authenticatedKeys == [alice.publicKey] }

        let written = logs.entries.map(\.message).joined(separator: "\n")
        #expect(!logs.entries.isEmpty)
        for secret in [
            alice.publicKey.hexEncodedString(),
            Hex.encode(alice.rawRepresentation),
            "relay.example.com",
            event.id.hexEncodedString(),
            login.id.hexEncodedString(),
            "words only the reader should see",
            "banned",
            "challenge-1"
        ] {
            #expect(!written.contains(secret), "The log shows \(secret)")
        }
    }
}
