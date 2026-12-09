import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct PeerSessionTests {
    func session(
        _ engine: InMemoryPeerConnectionEngine,
        role: PeerSession.Role,
        policy: ICEPolicy = ICEPolicy(),
        preferences: CodecPreferences = CodecPreferences(),
        tracks: Set<TrackKind> = [.audio],
        clock: some Clock<Duration> = ImmediateClock()
    ) -> PeerSession {
        PeerSession(engine: engine, role: role, policy: policy, preferences: preferences, tracks: tracks, clock: clock)
    }

    /// A caller and a contact's callee whose call is connected and accepted.
    func connectedCall(_ engine: InMemoryPeerConnectionEngine) async throws -> (PeerSession, PeerSession) {
        let caller = session(engine, role: .caller)
        let callee = session(engine, role: .callee(.contact))
        try await caller.receive(callee.answer(caller.offer()))
        try await callee.accept()
        try await caller.receive(#require(await callee.nextDescription()))
        return (caller, callee)
    }

    func candidateLines(_ description: SessionDescription) -> [String] {
        SDP.lines(description.sdp).filter { $0.hasPrefix("a=candidate:") }.map { String($0.dropFirst(2)) }
    }

    // MARK: Offers and candidates

    @Test("An offer is tuned, and carries only the candidates the connection offers, in the policy's order")
    func offerCarriesFilteredOrderedCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine(candidates: [
            Lines.hostIPv4, Lines.linkLocalIPv6, Lines.hostIPv6, Lines.translator
        ].map(ICECandidate.sample))
        let caller = session(engine, role: .caller)
        let offer = try await caller.offer()
        #expect(offer.kind == .offer)
        #expect(candidateLines(offer) == [Lines.hostIPv6, Lines.hostIPv4])
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: offer.sdp)?.contains("usedtx=1") == true)
        let connection = try #require(engine.connections.first)
        #expect(connection.tracks == [.audio])
        #expect(connection.configuration.candidatePoolSize == 0)
    }

    @Test("Candidates gathered after the description go out once each; those it carried don't")
    func trickleOnlyWhatTheDescriptionLacked() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        _ = try await caller.offer()
        let connection = try #require(engine.connections.first)
        var signals = caller.signals.makeAsyncIterator()
        connection.emit(.candidateGathered(.sample(Lines.hostIPv6)))
        connection.emit(.candidateGathered(.sample(Lines.serverReflexive)))
        connection.emit(.candidateGathered(.sample(Lines.linkLocalIPv4)))
        connection.emit(.candidateGathered(.sample(Lines.serverReflexive)))
        connection.emit(.candidateGathered(.sample(Lines.relay)))
        var trickled: [String] = []
        while trickled.count < 2, let signal = await next(&signals) {
            if case .candidate(let candidate) = signal {
                trickled.append(candidate.line)
            }
        }
        #expect(trickled == [Lines.serverReflexive, Lines.relay])
    }

    @Test("Without bundling, the offer goes at once")
    func offerWithoutBundling() async throws {
        let clock = ImmediateClock()
        let policy = ICEPolicy(bundlesCandidates: false)
        let caller = session(InMemoryPeerConnectionEngine(), role: .caller, policy: policy, clock: clock)
        try await caller.makeOffer()
        #expect(clock.sleeps.isEmpty)
    }

    @Test("A connection the engine can't make fails the offer, and the next offer tries again")
    func engineFailure() async throws {
        let engine = InMemoryPeerConnectionEngine()
        engine.failNext(.makePeerConnection, with: .engineFailed(code: 7))
        let caller = session(engine, role: .caller)
        await #expect(throws: RTCError.engineFailed(code: 7)) { try await caller.makeOffer() }
        try await caller.makeOffer()
        #expect(engine.connections.count == 1)
    }

    @Test("A connection whose tracks fail to set up is closed, and the next offer makes a whole one")
    func halfMadeConnectionIsDropped() async throws {
        let engine = InMemoryPeerConnectionEngine()
        engine.failNext(.addTrack, with: .engineFailed(code: 4))
        let caller = session(engine, role: .caller)
        await #expect(throws: RTCError.engineFailed(code: 4)) { try await caller.makeOffer() }
        let offer = try await caller.offer()
        #expect(offer.kind == .offer)
        #expect(engine.connections.count == 2)
        #expect(engine.connections.first?.isClosed == true)
        #expect(engine.connections.last?.tracks == [.audio])
        #expect(engine.connections.last?.isClosed == false)
    }

    @Test("Each description is signalled before the candidates gathered after it, even those it doesn't carry")
    func descriptionGoesBeforeItsCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine(describesCandidates: false)
        let caller = session(engine, role: .caller)
        try await caller.makeOffer()
        let signals = await caller.signalsUntilClosed()
        guard case .description(let offer)? = signals.first else {
            Issue.record("The first signal isn't the offer: \(signals)")
            return
        }
        #expect(offer.kind == .offer)
        #expect(candidateLines(offer).isEmpty)
        let candidates = signals.dropFirst().compactMap { signal -> String? in
            if case .candidate(let candidate) = signal { candidate.line } else { nil }
        }
        #expect(candidates == [Lines.hostIPv6, Lines.hostIPv4])
    }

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
        for _ in 0..<1_000 {
            let isAccepted = await callee.isAccepted
            let isNegotiating = await callee.isNegotiating
            if isAccepted, !isNegotiating { break }
            clock.advance(by: GatheringWait.settleTime)
            await Task.yield()
        }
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

    // MARK: What comes from the other side

    @Test("Descriptions that aren't SDP, are too large, or answer no offer are turned away")
    func turnsAwayBadDescriptions() async throws {
        let caller = session(InMemoryPeerConnectionEngine(), role: .caller)
        await #expect(throws: RTCError.invalidDescription) {
            try await caller.receive(SessionDescription(kind: .offer, sdp: "hello"))
        }
        let huge = "v=0\r\n" + String(repeating: "a", count: SessionDescription.maximumSize)
        await #expect(throws: RTCError.invalidDescription) {
            try await caller.receive(SessionDescription(kind: .offer, sdp: huge))
        }
        await #expect(throws: RTCError.invalidDescription) {
            try await caller.receive(SessionDescription(kind: .answer, sdp: SDP.voiceOffer))
        }
    }

    @Test("An offer that crosses the caller's own is turned away; the caller's answer still comes")
    func glareLeavesTheCallerOffering() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let (caller, callee) = try await connectedCall(engine)
        let renegotiation = try await caller.offer()
        let crossing = try await callee.offer()
        await #expect(throws: RTCError.invalidDescription) { try await caller.receive(crossing) }
        #expect(renegotiation.kind == .offer)
    }

    @Test("Remote candidates before the description are kept, then added once each, in order")
    func keepsEarlyRemoteCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let offer = try await caller.offer()
        await caller.receive(.sample(Lines.hostIPv6))
        await caller.receive(.sample(Lines.hostIPv4))
        await caller.receive(.sample(Lines.hostIPv6))
        let connection = try #require(engine.connections.first)
        #expect(connection.remoteCandidates.isEmpty)

        let answer = try await session(engine, role: .callee(.contact)).answer(offer)
        try await caller.receive(answer)
        #expect(connection.remoteCandidates.map(\.line) == [Lines.hostIPv6, Lines.hostIPv4])
        await caller.receive(.sample(Lines.relay))
        #expect(connection.remoteCandidates.map(\.line) == [Lines.hostIPv6, Lines.hostIPv4, Lines.relay])
    }

    @Test("Past the most remote candidates a session takes, the rest are dropped")
    func capsRemoteCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.receive(session(engine, role: .callee(.contact)).answer(caller.offer()))
        for number in 0...PeerSession.maximumRemoteCandidates {
            await caller.receive(.sample(Lines.hostIPv6(number, network: number)))
        }
        #expect(engine.connections.first?.remoteCandidates.count == PeerSession.maximumRemoteCandidates)
    }

    @Test("A remote candidate the connection refuses is let go, and the session goes on")
    func refusedCandidate() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.receive(session(engine, role: .callee(.contact)).answer(caller.offer()))
        engine.failNext(.addRemoteCandidate, with: .engineFailed(code: 1))
        await caller.receive(.sample(Lines.hostIPv6))
        await caller.receive(.sample(Lines.hostIPv4))
        #expect(engine.connections.first?.remoteCandidates.map(\.line) == [Lines.hostIPv4])
    }

    // MARK: Connecting

    @Test("Two sessions connect, select the engine's pair, and read their quality")
    func connects() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let callee = session(engine, role: .callee(.contact))
        var events = caller.events.makeAsyncIterator()
        try await caller.receive(callee.answer(caller.offer()))
        let path = await first(in: &events) { if case .pairSelected = $0 { true } else { false } }
        #expect(path == .pairSelected(engine.selectedPair))
        let connected = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        #expect(connected != nil)
        #expect(await caller.pair == engine.selectedPair)
        let quality = try await caller.quality()
        #expect(quality.pair == engine.selectedPair)
        #expect(quality.roundTrip == .milliseconds(40))
    }

    @Test("Before its connection is made a session's quality is empty; closed, it throws")
    func qualityBeforeAndAfter() async throws {
        let caller = session(InMemoryPeerConnectionEngine(), role: .caller)
        #expect(try await caller.quality() == CallQuality())
        await caller.close()
        await #expect(throws: RTCError.connectionClosed) { try await caller.quality() }
    }

    @Test("A data channel opened before the offer opens as the call connects, and carries data")
    func dataChannels() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let callee = session(engine, role: .callee(.contact))
        let channel = DataChannelConfiguration(label: "state", isOrdered: false, maximumRetransmits: 0)
        try await caller.openDataChannel(channel)
        await #expect(throws: RTCError.dataChannelNotOpen) { try await caller.send(Data([1]), on: "state") }
        var calleeEvents = callee.events.makeAsyncIterator()
        try await caller.receive(callee.answer(caller.offer()))
        #expect(engine.connections.first?.dataChannels == ["state"])
        try await caller.send(Data([1, 2, 3]), on: "state")
        let received = await first(in: &calleeEvents) { if case .dataReceived = $0 { true } else { false } }
        #expect(received == .dataReceived(Data([1, 2, 3]), label: "state"))
        await #expect(throws: RTCError.dataChannelNotOpen) { try await caller.send(Data([1]), on: "other") }
    }
}
