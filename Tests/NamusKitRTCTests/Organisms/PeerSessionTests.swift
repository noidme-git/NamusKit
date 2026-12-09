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
        media: Set<MediaKind> = [.audio],
        clock: some Clock<Duration> = ImmediateClock()
    ) -> PeerSession {
        PeerSession(engine: engine, role: role, policy: policy, preferences: preferences, media: media, clock: clock)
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
        let offer = try await caller.makeOffer()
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
        _ = try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.candidateGathered(.sample(Lines.hostIPv6)))
        connection.emit(.candidateGathered(.sample(Lines.serverReflexive)))
        connection.emit(.candidateGathered(.sample(Lines.linkLocalIPv4)))
        connection.emit(.candidateGathered(.sample(Lines.serverReflexive)))
        connection.emit(.candidateGathered(.sample(Lines.relay)))
        var trickled: [String] = []
        while trickled.count < 2, let event = await next(&events) {
            if case .candidate(let candidate) = event {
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
        _ = try await caller.makeOffer()
        #expect(clock.sleeps.isEmpty)
    }

    @Test("A connection the engine can't make fails the offer, and the next offer tries again")
    func engineFailure() async throws {
        let engine = InMemoryPeerConnectionEngine()
        engine.failNext(.makePeerConnection, with: .engineFailed(code: 7))
        let caller = session(engine, role: .caller)
        await #expect(throws: RTCError.engineFailed(code: 7)) { try await caller.makeOffer() }
        _ = try await caller.makeOffer()
        #expect(engine.connections.count == 1)
    }

    // MARK: Ringing

    @Test("A stranger's call gathers nothing and sends nothing before it's accepted")
    func strangerWaitsForAccept() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let offer = try await caller.makeOffer()
        let callee = session(engine, role: .callee(.stranger))

        #expect(await callee.prepareWhileRinging() == false)
        #expect(try await callee.receive(offer) == nil)
        await callee.receive(.sample(Lines.hostIPv6))
        #expect(engine.connections.count == 1)

        let answer = try #require(try await callee.accept())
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
        let offer = try await caller.makeOffer()
        let callee = session(engine, role: .callee(.contact))

        #expect(await callee.prepareWhileRinging())
        let connection = try #require(engine.connections.last)
        #expect(connection.configuration.candidatePoolSize == 1)
        let provisional = try #require(try await callee.receive(offer))
        #expect(provisional.kind == .provisionalAnswer)
        #expect(connection.isSending(.audio) == false)
        #expect(engine.connections.count == 2)

        let answer = try #require(try await callee.accept())
        #expect(answer.kind == .answer)
        #expect(connection.isSending(.audio) == true)
        #expect(try await callee.accept() == nil)
    }

    @Test("Under the never policy, a contact's offer waits for accept too")
    func neverPolicyHoldsContacts() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let offer = try await session(engine, role: .caller).makeOffer()
        let callee = session(engine, role: .callee(.contact), policy: ICEPolicy(gatheringWhileRinging: .never))
        #expect(await callee.prepareWhileRinging() == false)
        #expect(try await callee.receive(offer) == nil)
        #expect(try await callee.accept()?.kind == .answer)
    }

    @Test("A caller has nothing to prepare or accept")
    func callerNeitherPreparesNorAccepts() async throws {
        let caller = session(InMemoryPeerConnectionEngine(), role: .caller)
        #expect(await caller.prepareWhileRinging() == false)
        #expect(try await caller.accept() == nil)
        #expect(await caller.isAccepted)
    }

    @Test("Accepting before the offer comes answers it finally as it comes")
    func acceptBeforeTheOffer() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let callee = session(engine, role: .callee(.stranger))
        #expect(try await callee.accept() == nil)
        let offer = try await session(engine, role: .caller).makeOffer()
        #expect(try await callee.receive(offer)?.kind == .answer)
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

    @Test("Remote candidates before the description are kept, then added once each, in order")
    func keepsEarlyRemoteCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        _ = try await caller.makeOffer()
        await caller.receive(.sample(Lines.hostIPv6))
        await caller.receive(.sample(Lines.hostIPv4))
        await caller.receive(.sample(Lines.hostIPv6 + " ufrag abcd"))
        let connection = try #require(engine.connections.first)
        #expect(connection.remoteCandidates.isEmpty)

        let answer = try #require(try await session(engine, role: .callee(.contact)).receive(caller.makeOffer()))
        _ = try await caller.receive(answer)
        #expect(connection.remoteCandidates.map(\.line) == [Lines.hostIPv6, Lines.hostIPv4])
        await caller.receive(.sample(Lines.relay))
        #expect(connection.remoteCandidates.map(\.line) == [Lines.hostIPv6, Lines.hostIPv4, Lines.relay])
    }

    @Test("Past the most remote candidates a session takes, the rest are dropped")
    func capsRemoteCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let answer = try #require(try await session(engine, role: .callee(.contact)).receive(caller.makeOffer()))
        _ = try await caller.receive(answer)
        for number in 0...PeerSession.maximumRemoteCandidates {
            await caller.receive(.sample(Lines.hostIPv6(number, network: number)))
        }
        #expect(engine.connections.first?.remoteCandidates.count == PeerSession.maximumRemoteCandidates)
    }

    @Test("A remote candidate the connection refuses is let go, and the session goes on")
    func refusedCandidate() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        let answer = try #require(try await session(engine, role: .callee(.contact)).receive(caller.makeOffer()))
        _ = try await caller.receive(answer)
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
        let provisional = try #require(try await callee.receive(caller.makeOffer()))
        _ = try await caller.receive(provisional)
        let path = await first(in: &events) { if case .pathChanged = $0 { true } else { false } }
        #expect(path == .pathChanged(engine.selectedPair))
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
        _ = try await caller.receive(#require(try await callee.receive(caller.makeOffer())))
        #expect(engine.connections.first?.dataChannels == ["state"])
        try await caller.send(Data([1, 2, 3]), on: "state")
        let received = await first(in: &calleeEvents) { if case .dataReceived = $0 { true } else { false } }
        #expect(received == .dataReceived(Data([1, 2, 3]), label: "state"))
        await #expect(throws: RTCError.dataChannelNotOpen) { try await caller.send(Data([1]), on: "other") }
    }
}
