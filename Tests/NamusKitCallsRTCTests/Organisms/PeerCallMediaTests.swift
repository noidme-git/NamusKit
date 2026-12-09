import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitCallsRTC
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct PeerCallMediaTests {
    let engine = InMemoryPeerConnectionEngine()

    func media(audio: CallAudio? = nil, engine: InMemoryPeerConnectionEngine? = nil) -> PeerCallMedia {
        PeerCallMedia(engine: engine ?? self.engine, audio: audio, clock: ImmediateClock())
    }

    @Test("A call between two devices: offer, provisional answer while ringing, answer, connected both ways")
    func wholeCall() async throws {
        let callID = UUID()
        let caller = media()
        let callee = media()

        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())
        #expect(offer.kind == .offer)

        await callee.ring(callID, from: .contact, hasVideo: false)
        try await callee.receive(offer, for: callID)
        let provisional = try #require(await callee.nextDescription())
        #expect(provisional.kind == .provisionalAnswer)
        try await caller.receive(provisional, for: callID)
        let connected = await caller.firstChange { $0.state == .connected }
        #expect(connected == PeerCallMedia.ConnectionChange(callID: callID, state: .connected))

        try await callee.start(call(callID, .incoming))
        let answer = try #require(await callee.nextDescription())
        #expect(answer.kind == .answer)
        try await caller.receive(answer, for: callID)
        #expect(await callee.session(for: callID)?.isAccepted == true)
    }

    @Test("A call that didn't ring here first is a stranger's: its offer waits for the answer")
    func unrungCallIsAStrangers() async throws {
        let callID = UUID()
        let caller = media()
        let callee = media()
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())

        await callee.ring(callID, from: .stranger, hasVideo: false)
        try await callee.receive(offer, for: callID)
        #expect(engine.connections.count == 1)
        try await callee.start(call(callID, .incoming))
        #expect(await callee.nextDescription()?.kind == .answer)
    }

    @Test("A call's first signal is its description, even when the engine's description lags its candidates")
    func descriptionIsSignalledFirst() async throws {
        let callID = UUID()
        let media = media(engine: InMemoryPeerConnectionEngine(describesCandidates: false))
        var signals = media.signals.makeAsyncIterator()
        try await media.start(call(callID, .outgoing))
        let first = await signals.next()
        #expect(first?.sessionDescription?.kind == .offer)
        let second = await signals.next()
        guard case .candidate(_, let candidateCall)? = second else {
            Issue.record("No candidate after the offer: \(String(describing: second))")
            return
        }
        #expect(candidateCall == callID)
    }

    @Test("Signals for a call with no session are turned away")
    func unknownCall() async {
        let media = media()
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(voiceOffer, for: UUID()) }
        let candidate = ICECandidate.sample(Lines.hostIPv6)
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(candidate, for: UUID()) }
        await #expect(throws: RTCError.sessionNotFound) { try await media.recover(UUID()) }
        await #expect(throws: RTCError.sessionNotFound) { try await media.setVideo(true, for: UUID()) }
    }

    @Test("Muting, holding and stopping reach the call's connection; holding keeps a paused video paused")
    func controls() async throws {
        let callID = UUID()
        let media = media()
        let outgoing = call(callID, .outgoing, video: true, muted: true)
        try await media.start(outgoing)
        let connection = try #require(engine.connections.first)
        #expect(connection.tracks == [.audio, .video])
        #expect(connection.isSending(.audio) == false)

        await media.setMuted(false, for: outgoing)
        #expect(connection.isSending(.audio) == true)
        var unmuted = outgoing
        unmuted.isMuted = false
        await media.setHeld(true, for: unmuted)
        #expect(connection.isSending(.audio) == false)
        #expect(connection.isSending(.video) == false)
        await media.setHeld(false, for: unmuted)
        #expect(connection.isSending(.audio) == true)
        #expect(connection.isSending(.video) == true)

        await media.session(for: callID)?.setSending(.video, isEnabled: false)
        await media.setHeld(true, for: unmuted)
        await media.setHeld(false, for: unmuted)
        #expect(connection.isSending(.video) == false)

        await media.stop(unmuted)
        #expect(connection.isClosed)
        #expect(await media.session(for: callID) == nil)
        let closed = await media.firstChange { $0.state == .closed }
        #expect(closed?.callID == callID)
        await media.stop(unmuted)
    }

    @Test("Turning video on adds its track, offers it, and makes the call's audio a video call's")
    func turnsVideoOn() async throws {
        let callID = UUID()
        let audio = CallAudio(session: InMemoryCallAudioSession(), activation: .byApp)
        let media = media(audio: audio)
        try await media.start(call(callID, .outgoing))
        #expect(await media.nextDescription()?.kind == .offer)
        let connection = try #require(engine.connections.first)
        await media.startAudio()
        #expect(await audio.isVideo == false)

        try await media.setVideo(true, for: callID)
        #expect(connection.tracks == [.audio, .video])
        #expect(connection.offers == [false, false])
        #expect(await media.nextDescription()?.kind == .offer)
        #expect(await audio.isVideo)

        try await media.setVideo(true, for: callID)
        #expect(connection.offers == [false, false])
        try await media.setVideo(false, for: callID)
        #expect(connection.tracks == [.audio])
        #expect(await audio.isVideo == false)
    }

    @Test("A callee's video goes on without an offer: the caller makes the offers")
    func calleeVideoMakesNoOffer() async throws {
        let callID = UUID()
        let media = media()
        await media.ring(callID, from: .contact, hasVideo: false)
        try await media.setVideo(true, for: callID)
        #expect(engine.connections.first?.tracks == [.audio, .video])
        #expect(engine.connections.first?.offers == [])
    }

    @Test("Ringing twice keeps the first session")
    func ringsOnce() async {
        let callID = UUID()
        let media = media()
        await media.ring(callID, from: .contact, hasVideo: false)
        let first = await media.session(for: callID)
        await media.ring(callID, from: .stranger, hasVideo: true)
        #expect(await media.session(for: callID) === first)
        #expect(engine.connections.count == 1)
    }

    @Test("Call audio starts the session before the engine's audio, and stops it after")
    func audio() async throws {
        let session = InMemoryCallAudioSession()
        let audio = CallAudio(session: session, activation: .byApp)
        let media = media(audio: audio)
        await media.startAudio()
        #expect(engine.isAudioEnabled)
        #expect(session.activations == [true])
        await media.stopAudio()
        #expect(!engine.isAudioEnabled)
        #expect(session.activations == [true, false])
    }

    @Test("A failed offer fails the call's start")
    func failedStart() async {
        engine.failNext(.makeOffer, with: .engineFailed(code: 2))
        let media = media()
        await #expect(throws: RTCError.engineFailed(code: 2)) { try await media.start(call(UUID(), .outgoing)) }
    }

    @Test("Recovering a call still checking sends a new offer")
    func recovers() async throws {
        let callID = UUID()
        let media = media()
        try await media.start(call(callID, .outgoing))
        _ = await media.nextDescription()
        try await media.recover(callID)
        #expect(await media.nextDescription()?.kind == .offer)
        #expect(engine.connections.first?.offers == [false, false])
    }
}
