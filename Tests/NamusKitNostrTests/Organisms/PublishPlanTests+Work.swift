import Foundation
@testable import NamusKitNostr
import NamusKitRealtime
import NamusKitTesting
import Testing

/// A `pow:` answer (NIP-13) under a plan: made good by more work at the difficulty the relay publishes, when the
/// plan's budget for work reaches it, and final otherwise.
extension PublishPlanTests {
    /// A plan that may mine an event to as many as 16 zero bits when a relay asks for more.
    static let workUpTo16Bits = PublishPlan(proofOfWork: ProofOfWork(targetBits: 16))

    /// A relay that publishes `bits` as the work it asks for, in a pool whose information it has read, with its socket.
    func relayAskingForWork(_ bits: Int) async throws -> (PlanHarness, ScriptedSocket) {
        let relay = try InformedRelay(#"{"limitation":{"min_pow_difficulty":\#(bits)}}"#)
        let harness = PlanHarness([relay.url], information: relay.fetcher)
        let sockets = try await harness.open()
        #expect(await harness.pool.information(for: relay.url)?.limits.minPowDifficulty == bits)
        return (harness, sockets[0])
    }

    @Test func aPowAnswerWithABudgetIsARemakeForTheWorkTheRelayAsksFor() async throws {
        let (harness, socket) = try await relayAskingForWork(12)
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: [socket],
            answers: [ok(event, "pow: difficulty 0 is less than 12")]
        )

        #expect(result.verdict == .remake(.moreWork(bits: 12)))
    }

    @Test func withoutABudgetForWorkAPowAnswerIsFinal() async throws {
        let (harness, socket) = try await relayAskingForWork(12)
        let event = try makeEvent()

        let result = try await publish(
            event, plan: PublishPlan(), in: harness, on: [socket], answers: [ok(event, "pow: not enough work")]
        )

        #expect(result.verdict == .refused(RelayReason("pow: not enough work")))
    }

    @Test func aPowAnswerAskingForMoreWorkThanTheBudgetIsFinal() async throws {
        let (harness, socket) = try await relayAskingForWork(20)
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: [socket], answers: [ok(event, "pow: not enough work")]
        )

        #expect(result.verdict == .refused(RelayReason("pow: not enough work")))
    }

    @Test func aPowAnswerFromARelayThatPublishesNoDifficultyIsFinal() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: sockets, answers: [ok(event, "pow: not enough work")]
        )

        #expect(result.verdict == .refused(RelayReason("pow: not enough work")))
    }

    @Test func aPowAnswerToAnEventThatHasTheWorkTheRelayAsksForIsFinal() async throws {
        let (harness, socket) = try await relayAskingForWork(4)
        let unsigned = UnsignedEvent(author: alice.publicKey, kind: .textNote, content: "worked", createdAt: fixedNow)
        let event = try await ProofOfWork(targetBits: 4).mine(unsigned, clock: ManualClock()).signed(with: alice)
        #expect(ProofOfWork.credit(of: event) == 4)

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: [socket], answers: [ok(event, "pow: not enough work")]
        )

        #expect(result.verdict == .refused(RelayReason("pow: not enough work")))
    }
}
