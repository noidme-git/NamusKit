import Foundation
import NamusKitCalls
import NamusKitTesting
import Testing
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct PeerCallMediaTests {
    let engine = InMemoryPeerConnectionEngine()

    func media(audio: CallAudio? = nil) -> PeerCallMedia {
        PeerCallMedia(engine: engine, audio: audio, clock: ImmediateClock())
    }

    func call(_ id: UUID, _ direction: Call.Direction, video: Bool = false, muted: Bool = false) -> Call {
        Call(id: id, direction: direction, handle: CallHandle("handle"), hasVideo: video, isMuted: muted)
    }

    func description(_ signal: PeerCallMedia.Signal?) -> SessionDescription? {
        if case .description(let description, _)? = signal { description } else { nil }
    }

    @Test("A call between two devices: offer, provisional answer while ringing, answer, connected both ways")
    func wholeCall() async throws {
        let callID = UUID()
        let caller = media()
        let callee = media()
        var callerSignals = caller.signals.makeAsyncIterator()
        var calleeSignals = callee.signals.makeAsyncIterator()
        var callerChanges = caller.connectionChanges.makeAsyncIterator()

        try await caller.start(call(callID, .outgoing))
        let offerSignal = await next(&callerSignals)
        let offer = try #require(description(offerSignal))
        #expect(offer.kind == .offer)

        await callee.ring(callID, from: .contact, hasVideo: false)
        try await callee.receive(offer, for: callID)
        let provisionalSignal = await next(&calleeSignals)
        let provisional = try #require(description(provisionalSignal))
        #expect(provisional.kind == .provisionalAnswer)
        try await caller.receive(provisional, for: callID)
        let connected = await first(in: &callerChanges) { $0.state == .connected }
        #expect(connected == PeerCallMedia.ConnectionChange(callID: callID, state: .connected))

        try await callee.start(call(callID, .incoming))
        let answerSignal = await next(&calleeSignals)
        let answer = try #require(description(answerSignal))
        #expect(answer.kind == .answer)
        try await caller.receive(answer, for: callID)
        #expect(await callee.session(for: callID)?.isAccepted == true)
    }

    @Test("A call that didn't ring here first is a stranger's: its offer waits for the answer")
    func unrungCallIsAStrangers() async throws {
        let callID = UUID()
        let caller = media()
        let callee = media()
        var callerSignals = caller.signals.makeAsyncIterator()
        var calleeSignals = callee.signals.makeAsyncIterator()
        try await caller.start(call(callID, .outgoing))
        let offerSignal = await next(&callerSignals)
        let offer = try #require(description(offerSignal))

        await callee.ring(callID, from: .stranger, hasVideo: false)
        try await callee.receive(offer, for: callID)
        #expect(engine.connections.count == 1)
        try await callee.start(call(callID, .incoming))
        let answerSignal = await next(&calleeSignals)
        #expect(description(answerSignal)?.kind == .answer)
    }

    @Test("Signals for a call with no session are turned away")
    func unknownCall() async {
        let media = media()
        await #expect(throws: RTCError.sessionNotFound) {
            try await media.receive(SessionDescription(kind: .offer, sdp: SDP.voiceOffer), for: UUID())
        }
        let candidate = ICECandidate.sample(Lines.hostIPv6)
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(candidate, for: UUID()) }
        await #expect(throws: RTCError.sessionNotFound) { try await media.recover(UUID()) }
    }

    @Test("Muting, holding and stopping reach the call's connection")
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

        var changes = media.connectionChanges.makeAsyncIterator()
        await media.stop(unmuted)
        #expect(connection.isClosed)
        #expect(await media.session(for: callID) == nil)
        let closed = await first(in: &changes) { $0.state == .closed }
        #expect(closed?.callID == callID)
        await media.stop(unmuted)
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
        var signals = media.signals.makeAsyncIterator()
        try await media.start(call(callID, .outgoing))
        _ = await next(&signals)
        try await media.recover(callID)
        let offerSignal = await next(&signals)
        #expect(description(offerSignal)?.kind == .offer)
        #expect(engine.connections.first?.offers == [false, false])
    }
}
