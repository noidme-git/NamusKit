import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitCalls
@testable import NamusKitCallsRTC
@testable import NamusKitRTC

@Suite(.timeLimit(.minutes(1)))
struct PeerCallMediaTests {
    let engine = InMemoryPeerConnectionEngine()

    @Test("A call between two devices: offer, provisional answer while ringing, answer, connected both ways")
    func wholeCall() async throws {
        let callID = UUID()
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)

        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())
        #expect(offer.kind == .offer)

        await callee.prepare(call(callID, .incoming))
        try await callee.receive(offer, for: callID)
        let provisional = try #require(await callee.nextDescription())
        #expect(provisional.kind == .provisionalAnswer)
        let events = await caller.events()
        try await caller.receive(provisional, for: callID)
        let connected = await first(in: events) { $0 == .connectionStateChanged(.connected, callID: callID) }
        #expect(connected != nil)

        try await callee.start(call(callID, .incoming))
        let answer = try #require(await callee.nextDescription())
        #expect(answer.kind == .answer)
        try await caller.receive(answer, for: callID)
        #expect(await callee.session(for: callID)?.isAccepted == true)
    }

    @Test("A stranger's call that rings here holds its offer, and makes no connection, until it's answered")
    func strangersOfferWaits() async throws {
        let callID = UUID()
        let caller = makeMedia(engine)
        let callee = makeMedia(engine, trust: .stranger)
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())

        await callee.prepare(call(callID, .incoming))
        try await callee.receive(offer, for: callID)
        #expect(engine.connections.count == 1)
        try await callee.start(call(callID, .incoming))
        #expect(await callee.nextDescription()?.kind == .answer)
    }

    @Test("A call that wasn't prepared as it rang is a stranger's, answered finally as its offer comes")
    func unpreparedCallIsAStrangers() async throws {
        let callID = UUID()
        let caller = makeMedia(engine)
        let callee = makeMedia(engine, trust: .contact)
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())

        try await callee.start(call(callID, .incoming))
        // The media takes every caller for a contact, but a call it never prepared is a stranger's.
        #expect(await callee.session(for: callID)?.role == .callee(.stranger))
        #expect(engine.connections.count == 1)
        try await callee.receive(offer, for: callID)
        #expect(await callee.nextDescription()?.kind == .answer)
        #expect(engine.connections.count == 2)
    }

    @Test("A call's first signal is its description, even when the engine's description lags its candidates")
    func descriptionIsSignalledFirst() async throws {
        let callID = UUID()
        let media = makeMedia(InMemoryPeerConnectionEngine(describesCandidates: false))
        var signals = await media.signals().makeAsyncIterator()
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
        let media = makeMedia(engine)
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(voiceOffer, for: UUID()) }
        let candidate = ICECandidate.sample(Lines.hostIPv6)
        await #expect(throws: RTCError.sessionNotFound) { try await media.receive(candidate, for: UUID()) }
        await #expect(throws: RTCError.sessionNotFound) { try await media.recover(UUID()) }
        await #expect(throws: RTCError.sessionNotFound) { try await media.setVideo(true, for: UUID()) }
    }

    @Test("Muting, holding and stopping reach the call's connection; holding keeps a paused video paused")
    func controls() async throws {
        let callID = UUID()
        let media = makeMedia(engine)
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

        let events = await media.events()
        await media.stop(unmuted)
        #expect(connection.isClosed)
        #expect(await media.session(for: callID) == nil)
        #expect(await first(in: events) { $0 == .connectionStateChanged(.closed, callID: callID) } != nil)
        await media.stop(unmuted)
    }

    @Test("Turning video on adds its track, offers it, and makes the call's audio a video call's")
    func turnsVideoOn() async throws {
        let callID = UUID()
        let audio = CallAudio(session: InMemoryCallAudioSession(), activation: .byApp)
        let media = makeMedia(engine, audio: audio)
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
        let media = makeMedia(engine)
        await media.prepare(call(callID, .incoming))
        try await media.setVideo(true, for: callID)
        #expect(engine.connections.first?.tracks == [.audio, .video])
        #expect(engine.connections.first?.offers == [])
    }

    @Test("Preparing twice keeps the first session; an outgoing call has nothing to prepare")
    func preparesOnce() async {
        let callID = UUID()
        let media = makeMedia(engine)
        await media.prepare(call(callID, .incoming))
        let first = await media.session(for: callID)
        await media.prepare(call(callID, .incoming, video: true))
        #expect(await media.session(for: callID) === first)
        #expect(engine.connections.count == 1)

        let outgoing = UUID()
        await media.prepare(call(outgoing, .outgoing))
        #expect(await media.session(for: outgoing) == nil)
    }

    @Test("Call audio starts the session before the engine's audio, and stops it after")
    func audio() async throws {
        let session = InMemoryCallAudioSession()
        let audio = CallAudio(session: session, activation: .byApp)
        let media = makeMedia(engine, audio: audio)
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
        let media = makeMedia(engine)
        await #expect(throws: RTCError.engineFailed(code: 2)) { try await media.start(call(UUID(), .outgoing)) }
    }

    // MARK: Streams

    @Test("A signalling loop cancelled and started again still gets every call's signals")
    func signalsOutliveACancelledReader() async throws {
        let media = makeMedia(engine)
        let reader = Task { for await _ in await media.signals() {} }
        reader.cancel()
        await reader.value

        try await media.start(call(UUID(), .outgoing))
        #expect(await media.nextDescription()?.kind == .offer)
    }

    @Test("Signals that come while no loop reads wait for the next one, except a stopped call's")
    func unreadSignalsWait() async throws {
        let media = makeMedia(engine)
        let stopped = call(UUID(), .outgoing)
        let kept = call(UUID(), .outgoing)
        try await media.start(stopped)
        try await media.start(kept)
        await media.stop(stopped)

        var signals = await media.signals().makeAsyncIterator()
        let first = await signals.next()
        #expect(first?.callID == kept.id)
        #expect(first?.sessionDescription?.kind == .offer)
    }

    @Test("What a call's data channel brings, and its opening, come out of the media's events")
    func dataChannelEvents() async throws {
        let callID = UUID()
        let caller = makeMedia(engine)
        let callee = makeMedia(engine)
        let calleeEvents = await callee.events()
        let callerEvents = await caller.events()
        try await caller.start(call(callID, .outgoing))
        let offer = try #require(await caller.nextDescription())
        try await caller.session(for: callID)?.openDataChannel(DataChannelConfiguration(label: "control"))
        await callee.prepare(call(callID, .incoming))
        try await callee.receive(offer, for: callID)
        try await caller.receive(#require(await callee.nextDescription()), for: callID)
        _ = await first(in: callerEvents) { $0 == .connectionStateChanged(.connected, callID: callID) }

        try await caller.session(for: callID)?.send(Data([1, 2, 3]), on: "control")
        var seen: [PeerCallMedia.Event] = []
        for await event in calleeEvents {
            seen.append(event)
            if case .dataReceived = event { break }
        }
        #expect(seen.contains(.dataChannelChanged(label: "control", isOpen: true, callID: callID)))
        #expect(seen.contains(.pairSelected(engine.selectedPair, callID: callID)))
        #expect(seen.last == .dataReceived(Data([1, 2, 3]), label: "control", callID: callID))
    }

    @Test("Recovering a call still checking sends a new offer")
    func recovers() async throws {
        let callID = UUID()
        let media = makeMedia(engine)
        try await media.start(call(callID, .outgoing))
        _ = await media.nextDescription()
        try await media.recover(callID)
        #expect(await media.nextDescription()?.kind == .offer)
        #expect(engine.connections.first?.offers == [false, false])
    }
}
