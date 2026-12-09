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
        _ = try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()

        connection.emit(.connectionStateChanged(.connecting))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connecting) }
        _ = try await caller.recover()
        #expect(connection.offers == [false, false])

        connection.emit(.connectionStateChanged(.connected))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }
        _ = try await caller.recover()
        #expect(connection.offers == [false, false, true])
        #expect(await caller.recoveryAttempts == 2)
    }

    @Test("A failed connection restarts ICE even before it ever connected")
    func failedRestarts() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        _ = try await caller.makeOffer()
        let connection = try #require(engine.connections.first)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.connectionStateChanged(.failed))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.failed) }
        _ = try await caller.recover()
        #expect(connection.offers == [false, true])
    }

    @Test("Recovery waits for a pair selected lately to settle, then restarts")
    func recoveryLetsANewPairSettle() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        _ = try await caller.makeOffer()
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
        let offer = try await recovery.value
        #expect(offer?.kind == .offer)
        #expect(connection.offers == [false, true])
    }

    @Test("A connection that comes back while its pair settles makes no offer")
    func reconnectedWhileSettling() async throws {
        let clock = ManualClock()
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock)
        _ = try await caller.makeOffer()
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
        #expect(try await recovery.value == nil)
        #expect(connection.offers == [false])
    }

    @Test("A connected session, a callee's, or one with no connection has nothing to recover")
    func nothingToRecover() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        #expect(try await caller.recover() == nil)
        let callee = session(engine, role: .callee(.contact))
        #expect(try await callee.recover() == nil)
        _ = try await caller.receive(#require(try await callee.receive(caller.makeOffer())))
        var events = caller.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        #expect(try await caller.recover() == nil)
    }

    // MARK: Media

    @Test("The senders get the tier's encodings once the other side's description is in")
    func encodingsFollowTheTier() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller, preferences: CodecPreferences(tier: .low), media: [.audio, .video])
        let answer = try #require(try await session(engine, role: .callee(.contact)).receive(caller.makeOffer()))
        _ = try await caller.receive(answer)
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
        let offer = try await session(engine, role: .caller).makeOffer()
        let callee = session(engine, role: .callee(.contact))
        _ = try await callee.receive(offer)
        await callee.setSending(.audio, isEnabled: false)
        _ = try await callee.accept()
        let connection = try #require(engine.connections.last)
        #expect(connection.isSending(.audio) == false)
        await callee.setSending(.audio, isEnabled: true)
        #expect(connection.isSending(.audio) == true)
    }

    @Test("A track added or removed during the call changes the connection")
    func addsAndRemovesTracks() async throws {
        let engine = InMemoryPeerConnectionEngine()
        let caller = session(engine, role: .caller)
        _ = try await caller.makeOffer()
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
        _ = try await caller.makeOffer()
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
