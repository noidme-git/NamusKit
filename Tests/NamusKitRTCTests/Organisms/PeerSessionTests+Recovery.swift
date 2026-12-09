import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitRTC

extension PeerSessionTests {
    // MARK: Recovery

    @Test("A connection still checking recovers on its ICE session; one that had connected restarts ICE")
    func recoveryKeepsCheckingPairs() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()

        connection.emit(.connectionStateChanged(.connecting))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connecting) }
        #expect(try await caller.recover())
        #expect(connection.offers == [false, false])

        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }
        #expect(try await caller.recover())
        #expect(connection.offers == [false, false, true])
        #expect(await caller.recoveryAttempts == 2)
    }

    @Test("A failed connection restarts ICE even before it ever connected")
    func failedRestarts() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.connectionStateChanged(.failed))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.failed) }
        try await caller.recover()
        #expect(connection.offers == [false, true])
    }

    @Test("Recovery waits for a pair selected lately to settle, then restarts")
    func recoveryLetsANewPairSettle() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        _ = try await caller.offer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.pairSelected(engine.selectedPair))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }

        let recovery = Task { try await caller.recover() }
        await clock.waitForSleepers(count: 1)
        #expect(connection.offers == [false])
        clock.advance(by: .seconds(3))
        #expect(try await recovery.value)
        #expect(await caller.nextDescription()?.kind == .offer)
        #expect(connection.offers == [false, true])
    }

    @Test("A recovery asked for while one waits does nothing: one offer goes")
    func recoversOnceAtATime() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.pairSelected(engine.selectedPair))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }

        let first = Task { try await caller.recover() }
        await clock.waitForSleepers(count: 1)
        #expect(try await caller.recover() == false)
        clock.advance(by: .seconds(3))
        #expect(try await first.value)
        #expect(connection.offers == [false, false])
        #expect(await caller.recoveryAttempts == 1)
    }

    @Test("A connection that comes back while its pair settles makes no offer")
    func reconnectedWhileSettling() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.pairSelected(engine.selectedPair))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }

        let recovery = Task { try await caller.recover() }
        await clock.waitForSleepers(count: 1)
        connection.emit(.connectionStateChanged(.connected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        clock.advance(by: .seconds(3))
        #expect(try await recovery.value == false)
        #expect(connection.offers == [false])
    }

    @Test("A connected session, a callee's, or one with no connection has nothing to recover")
    func nothingToRecover() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        #expect(try await caller.recover() == false)
        let callee = session(engine, role: .callee(.contact))
        #expect(try await callee.recover() == false)
        try await caller.receive(callee.answer(caller.offer()))
        var events = caller.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        #expect(try await caller.recover() == false)
    }

    // MARK: ICE generations

    @Test("Remote candidates are taken afresh in each ICE generation, past the cap of one generation in all")
    func eachGenerationTakesItsCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let (caller, callee) = try await connectedCall(engine)
        let connection = try #require(engine.connections.first)
        let perGeneration = 20
        let generations = 5
        for generation in 1...generations {
            let restart = try await caller.offer(restartsICE: true)
            let answer = try await callee.answer(restart)
            let fragment = try #require(SDPLines(answer.sdp).usernameFragment)
            // One of the new generation's candidates comes before its answer: it waits for it.
            let early = ICECandidate.sample(Lines.hostIPv6(generation * 100, network: 1) + " ufrag \(fragment)")
            await caller.receive(early)
            #expect(!connection.remoteCandidates.contains(early))
            try await caller.receive(answer)
            #expect(connection.remoteCandidates.contains(early))
            for number in 1..<perGeneration {
                let line = Lines.hostIPv6(generation * 100 + number, network: 1) + " ufrag \(fragment)"
                await caller.receive(.sample(line))
            }
        }
        #expect(connection.offers.filter(\.self).count == generations)
        #expect(connection.remoteCandidates.count == perGeneration * generations)
        #expect(perGeneration * generations > PeerSession.maximumRemoteCandidates)
    }

    @Test("A candidate seen in one generation is taken again in the next, and an older generation's isn't added")
    func generationsKeepTheirOwnCandidates() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let (caller, callee) = try await connectedCall(engine)
        let connection = try #require(engine.connections.first)
        func remoteFragment() -> String? {
            connection.remoteDescription.flatMap { SDPLines($0.sdp).usernameFragment }
        }
        let firstFragment = try #require(remoteFragment())
        await caller.receive(.sample(Lines.hostIPv6 + " ufrag \(firstFragment)"))
        try await caller.receive(callee.answer(caller.offer(restartsICE: true)))
        let secondFragment = try #require(remoteFragment())
        #expect(secondFragment != firstFragment)
        await caller.receive(.sample(Lines.hostIPv6 + " ufrag \(secondFragment)"))
        await caller.receive(.sample(Lines.hostIPv4 + " ufrag \(firstFragment)"))
        let key = ICECandidate.sample(Lines.hostIPv6).key
        #expect(connection.remoteCandidates.map(\.key) == [key, key])
        #expect(await caller.pendingRemoteCandidates.isEmpty)
        for _ in 1...3 {
            try await caller.receive(callee.answer(caller.offer(restartsICE: true)))
        }
        // Stragglers of every replaced generation are dropped, never kept waiting for a description that won't come.
        await caller.receive(.sample(Lines.hostIPv4 + " ufrag \(firstFragment)"))
        await caller.receive(.sample(Lines.hostIPv4 + " ufrag \(secondFragment)"))
        #expect(await caller.pendingRemoteCandidates.isEmpty)
        #expect(connection.remoteCandidates.count == 2)
    }

    @Test(
        "A callee answering an ICE restart offers, and waits for, the new generation's IPv6 host candidates",
        arguments: [true, false]
    )
    func remoteRestartGathersAgain(describesCandidates: Bool) async throws {
        let lines = [Lines.hostIPv6(1, network: 1), Lines.hostIPv6(2, network: 1), Lines.hostIPv4]
        let engine = InMemoryPeerConnectionEngine(
            candidates: lines.map(ICECandidate.sample),
            describesCandidates: describesCandidates
        )
        let (caller, callee) = try await connectedCall(engine)
        // The first generation's candidates, gathered for the provisional and the final answer, are all in.
        #expect(await eventually { await callee.gathering?.hosts == 2 * lines.count })

        let answer = try await callee.answer(caller.offer(restartsICE: true))
        // The restart answer's wait counts its own generation's candidates only.
        #expect(await eventually { await callee.gathering?.hosts == lines.count })
        let trickled = await callee.signalsUntilClosed().compactMap { signal -> ICECandidate? in
            if case .candidate(let candidate) = signal { candidate } else { nil }
        }
        let offered = candidateLines(answer).map(ICECandidate.sample) + trickled
        let firstGeneration = Set(engine.candidates.map(\.key))
        let ipv6Hosts = offered.filter { $0.kind == .host && $0.addressFamily == .ipv6 }
        #expect(ipv6Hosts.count == 2)
        #expect(ipv6Hosts.allSatisfy { !firstGeneration.contains($0.key) })
    }

    // MARK: Media

    @Test("The senders get the tier's encodings once the other side's description is in")
    func encodingsFollowTheTier() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, preferences: CodecPreferences(tier: .low), tracks: [.audio, .video])
        try await caller.receive(session(engine, role: .callee(.contact)).answer(caller.offer()))
        let connection = try #require(engine.connections.first)
        #expect(connection.audioEncoding?.bitrate == 12_000)
        #expect(connection.videoEncoding == QualityTier.low.video)
        #expect(connection.isSending(.video) == true)

        await caller.setTier(.lowest)
        #expect(connection.audioEncoding?.bitrate == 6_000)
        #expect(connection.audioEncoding?.packetTime == .milliseconds(120))
        #expect(connection.isSending(.video) == false)

        await caller.setTier(.normal)
        #expect(connection.videoEncoding == QualityTier.normal.video)
        #expect(connection.isSending(.video) == true)
    }

    @Test("Muting holds through accepting, and unmuting sends again")
    func mutingHolds() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let offer = try await session(engine, role: .caller).offer()
        let callee = session(engine, role: .callee(.contact))
        try await callee.receive(offer)
        await callee.setSending(.audio, isEnabled: false)
        try await callee.accept()
        let connection = try #require(engine.connections.last)
        #expect(connection.isSending(.audio) == false)
        await callee.setSending(.audio, isEnabled: true)
        #expect(connection.isSending(.audio) == true)
    }

    @Test("Holding sends nothing; resuming leaves paused tracks paused")
    func holdingKeepsWhatsPaused() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, tracks: [.audio, .video])
        try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        await caller.setSending(.video, isEnabled: false)
        await caller.setHeld(true)
        #expect(await caller.isHeld)
        #expect(connection.isSending(.audio) == false)
        #expect(connection.isSending(.video) == false)
        await caller.setHeld(false)
        #expect(connection.isSending(.audio) == true)
        #expect(connection.isSending(.video) == false)
    }

    @Test("A track added or removed during the call changes the connection")
    func addsAndRemovesTracks() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.makeOffer()
        try await caller.addTrack(.video)
        let connection = try #require(engine.connections.first)
        #expect(connection.tracks == [.audio, .video])
        await caller.removeTrack(.video)
        #expect(connection.tracks == [.audio])
        engine.failNext(.addTrack, with: .engineFailed(code: 3))
        await #expect(throws: RTCError.engineFailed(code: 3)) { try await caller.addTrack(.video) }
        #expect(connection.tracks == [.audio])
    }

    // MARK: Closing

    @Test("Closing closes the connection, reports it, finishes the events, and refuses more")
    func closes() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        try await caller.makeOffer()
        await caller.close()
        await caller.close()
        #expect(engine.connections.first?.isClosed == true)
        var closed = false
        for await event in caller.events where event == .connectionStateChanged(.closed) {
            closed = true
        }
        #expect(closed)
        await #expect(throws: RTCError.connectionClosed) { try await caller.makeOffer() }
        let offer = SessionDescription(kind: .offer, sdp: SDP.voiceOffer)
        await #expect(throws: RTCError.connectionClosed) { try await caller.receive(offer) }
    }
}
