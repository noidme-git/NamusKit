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

    @Test func aPowAnswerFromARelayThatPublishesNoDifficultyIsARemakeForTheWholeBudget() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: sockets,
            answers: [ok(event, "pow: difficulty 0 is less than 12")]
        )

        #expect(result.verdict == .remake(.moreWork(bits: 16)))
    }

    /// Once the event has all the work the plan may do, another `pow:` answer can't be made good, so it's final.
    @Test func aPowAnswerToAnEventWithTheWholeBudgetsWorkIsFinal() async throws {
        let harness = PlanHarness([relayURL])
        let sockets = try await harness.open()
        let unsigned = UnsignedEvent(author: alice.publicKey, kind: .textNote, content: "worked", createdAt: fixedNow)
        let event = try await ProofOfWork(targetBits: 4).mine(unsigned, clock: ManualClock()).signed(with: alice)
        #expect(ProofOfWork.credit(of: event) == 4)

        let result = try await publish(
            event, plan: PublishPlan(proofOfWork: ProofOfWork(targetBits: 4)), in: harness, on: sockets,
            answers: [ok(event, "pow: difficulty 4 is less than 12")]
        )

        #expect(result.verdict == .refused(RelayReason("pow: difficulty 4 is less than 12")))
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

    /// A pool of relays that publish `bits` as the work they ask for, in that order, each one's information read,
    /// with their sockets.
    func relaysAskingForWork(_ bits: [Int]) async throws -> (PlanHarness, [ScriptedSocket]) {
        let relays = try bits.map { try InformedRelay(#"{"limitation":{"min_pow_difficulty":\#($0)}}"#) }
        // Each stub server answers on its own host, which any of their fetchers reaches.
        let harness = PlanHarness(relays.map(\.url), information: relays[0].fetcher)
        let sockets = try await harness.open()
        for (relay, asked) in zip(relays, bits) {
            #expect(await harness.pool.information(for: relay.url)?.limits.minPowDifficulty == asked)
        }
        return (harness, sockets)
    }

    @Test func everyRelayNeededAsksForTheMostWorkAnyOfThemAsksFor() async throws {
        let (harness, sockets) = try await relaysAskingForWork([8, 12])
        let event = try makeEvent()
        let plan = PublishPlan(acceptance: .all, proofOfWork: ProofOfWork(targetBits: 16))

        let result = try await publish(
            event, plan: plan, in: harness, on: sockets, answers: [ok(event, "pow: more"), ok(event, "pow: more")]
        )

        #expect(result.verdict == .remake(.moreWork(bits: 12)))
    }

    @Test func anyOneRelayAsksForTheLeastWorkAnyOfThemAsksFor() async throws {
        let (harness, sockets) = try await relaysAskingForWork([12, 8])
        let event = try makeEvent()

        let result = try await publish(
            event, plan: Self.workUpTo16Bits, in: harness, on: sockets,
            answers: [ok(event, "pow: more"), ok(event, "pow: more")]
        )

        #expect(result.verdict == .remake(.moreWork(bits: 8)))
    }
}
