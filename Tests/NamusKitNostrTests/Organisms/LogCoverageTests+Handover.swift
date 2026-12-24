import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitRealtime
import Testing

extension LogCoverageTests {
    // MARK: Handing over to a new socket

    @Test func aHandoverLogsWhatTheNewSocketIsSentAndForgetsTheOldSocketsRefusalByCodeAndCount() async throws {
        let handover = HandoverHarness(log: log)
        let relay = handover.relay
        let first = try await handover.openFirstSocket()
        let second = try await handover.openSecondSocket()
        let window = try await handover.refuseOnTheFirstSocket(first, reason: RelayReason("auth-required: alice"))

        // The second socket's relay accepts the key; it's sent both, and the first socket's refusals are forgotten.
        second.deliver(.challenge("alice-challenge"))
        second.acknowledge(try await readChallengeResponse(on: second, challenge: "alice-challenge", key: alice))
        await handover.waitForTakeOver()
        second.acknowledge(window.event)
        _ = await window.publishing.value
        handover.clock.advance(by: .seconds(10))
        #expect(await eventually { await relay.isHoldingRefusal(of: "late") == false })

        let relayToken = token(relayURL)
        expectEntry(.debug, "nostr.relay", "Holding the refusal of \(token("late")) until the credentials are settled")
        expectEntry(.info, "nostr.relay", "Presenting 1 credentials to \(relayToken) on a new socket")
        expectEntry(.info, "nostr.relay", "\(relayToken) accepted \(token(alice.publicKey.hexEncodedString()))")
        expectEntry(
            .debug,
            "nostr.relay",
            "Restored 1 subscription(s) and sent 1 unanswered event(s) again on a new socket"
        )
        expectEntry(.debug, "nostr.relay", "Forgot the refusal of \(token("late")) from an earlier socket")
        expectNothingPersonal(revealing: [window.event])
        withExtendedLifetime(window.subscription) {}
    }
}
