import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitRTC

extension PeerSessionTests {
    // MARK: Ringing

    @Test("A stranger's call gathers nothing and sends nothing before it's accepted")
    func strangerWaitsForAccept() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let offer = try await caller.offer()
        let callee = session(engine, role: .callee(.stranger))

        #expect(await callee.prepareWhileRinging() == false)
        try await callee.receive(offer)
        await callee.receive(.sample(Lines.hostIPv6))
        #expect(engine.connections.count == 1)
        await #expect(throws: RTCError.notAccepted) { try await callee.makeOffer() }
        #expect(engine.connections.count == 1)

        try await callee.accept()
        let answer = try #require(await callee.nextDescription())
        #expect(answer.kind == .answer)
        let connection = try #require(engine.connections.last)
        #expect(engine.connections.count == 2)
        #expect(connection.remoteDescription?.kind == .offer)
        #expect(connection.remoteCandidates.map(\.line) == [Lines.hostIPv6])
        #expect(connection.isSending(.audio) == true)
    }

    @Test("A contact's call gathers while it rings, answers provisionally without sending, and finally on accept")
    func contactConnectsWhileRinging() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let offer = try await caller.offer()
        let callee = session(engine, role: .callee(.contact))

        #expect(await callee.prepareWhileRinging())
        let connection = try #require(engine.connections.last)
        #expect(connection.configuration.candidatePoolSize == 1)
        let provisional = try await callee.answer(offer)
        #expect(provisional.kind == .provisionalAnswer)
        #expect(connection.isSending(.audio) == false)
        #expect(engine.connections.count == 2)

        try await callee.accept()
        let answer = try #require(await callee.nextDescription())
        #expect(answer.kind == .answer)
        #expect(connection.isSending(.audio) == true)
        try await callee.accept()
        let rest = await callee.signalsUntilClosed()
        #expect(!rest.contains { if case .description = $0 { true } else { false } })
    }

    @Test("Accepting while a provisional answer waits for its candidates waits for it: it goes first, or not at all")
    func acceptWaitsForTheProvisionalAnswer() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let offer = try await session(engine, role: .caller).offer()
        let callee = session(engine, role: .callee(.contact), clock: clock)
        await callee.prepareWhileRinging()
        let receiving = Task { try await callee.receive(offer) }
        await clock.waitForSleepers(count: 1)
        let accepting = Task { try await callee.accept() }
        #expect(await eventually { await callee.isAcceptPending })
        // Each turn the answer isn't through yet, its candidates' wait runs out.
        #expect(await eventually {
            let isAccepted = await callee.isAccepted
            let isNegotiating = await callee.isNegotiating
            if isAccepted, !isNegotiating { return true }
            clock.advance(by: GatheringWait.settleTime)
            return false
        })
        try await receiving.value
        try await accepting.value

        let kinds = await callee.signalsUntilClosed().compactMap { signal -> SessionDescription.Kind? in
            if case .description(let description) = signal { description.kind } else { nil }
        }
        #expect(kinds == [.answer] || kinds == [.provisionalAnswer, .answer])
        #expect(engine.connections.last?.isSending(.audio) == true)
    }

    @Test("Under the never policy, a contact's offer waits for accept too")
    func neverPolicyHoldsContacts() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let offer = try await session(engine, role: .caller).offer()
        let callee = session(engine, role: .callee(.contact), policy: ICEPolicy(gatheringWhileRinging: .never))
        #expect(await callee.prepareWhileRinging() == false)
        try await callee.receive(offer)
        #expect(engine.connections.count == 1)
        try await callee.accept()
        #expect(await callee.nextDescription()?.kind == .answer)
    }

    @Test("A caller has nothing to prepare or accept")
    func callerNeitherPreparesNorAccepts() async throws {
        let caller = session(InMemoryPeerConnectionEngine(), role: .caller)
        #expect(await caller.prepareWhileRinging() == false)
        try await caller.accept()
        #expect(await caller.isAccepted)
        #expect(await caller.signalsUntilClosed().isEmpty)
    }

    @Test("Accepting before the offer comes answers it finally as it comes")
    func acceptBeforeTheOffer() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let callee = session(engine, role: .callee(.stranger))
        try await callee.accept()
        #expect(engine.connections.isEmpty)
        let offer = try await session(engine, role: .caller).offer()
        #expect(try await callee.answer(offer).kind == .answer)
    }

    @Test("An accept whose answer fails sends nothing, keeps a stranger's offer, and can be tried again")
    func acceptAgainAfterAFailedAnswer() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let offer = try await session(engine, role: .caller).offer()
        let callee = session(engine, role: .callee(.stranger))
        try await callee.receive(offer)
        engine.failNext(.makeAnswer, with: .engineFailed(code: 4))

        await #expect(throws: RTCError.engineFailed(code: 4)) { try await callee.accept() }
        try #require(await callee.isAccepted == false)
        let connection = try #require(engine.connections.last)
        #expect(connection.isSending(.audio) == false)

        try await callee.accept()
        #expect(await callee.isAccepted)
        #expect(await callee.nextDescription()?.kind == .answer)
        #expect(connection.isSending(.audio) == true)
    }
}
