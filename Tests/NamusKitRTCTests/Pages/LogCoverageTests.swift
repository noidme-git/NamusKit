import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitRTC

/// Every operation in this kit that does I/O, changes state, decides or fails writes to the log it's given: at the
/// level docs/KITS.md sets, under its type's category, and never with an address, a candidate line, a description's
/// text, a label the app passed in, or a call's identifier in the clear.
///
/// The tests drive sessions, call audio and the example, so they sit with the pages. `SystemCallAudioSession` talks to
/// AVAudioSession, on iOS only: here only that its source sets its category.
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let engine = InMemoryPeerConnectionEngine(candidates: [
        Lines.hostIPv6, Lines.linkLocalIPv6, Lines.hostIPv4, Lines.serverReflexive
    ].map(ICECandidate.sample))

    /// The log every part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    func session(
        _ role: PeerSession.Role,
        tracks: Set<TrackKind> = [.audio],
        clock: some Clock<Duration> = ImmediateClock()
    ) -> PeerSession {
        PeerSession(engine: engine, role: role, tracks: tracks, clock: clock, log: log)
    }

    // MARK: Sessions

    @Test("A call's sessions log each step, decision and failure under rtc.session")
    func sessionsLog() async throws {
        let caller = session(.caller, tracks: [.audio, .video])
        try await caller.openDataChannel(DataChannelConfiguration(label: "zebra-channel"))
        let offer = try await caller.offer()
        let callee = session(.callee(.contact))
        await callee.prepareWhileRinging()
        try await caller.receive(callee.answer(offer))
        try await callee.accept()
        try await caller.receive(#require(await callee.nextDescription()))
        var events = caller.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        try await caller.send(Data([1, 2]), on: "zebra-channel")
        _ = try await caller.quality()
        await caller.receive(.sample(Lines.relay))
        await caller.receive(.sample(Lines.relay))
        await caller.setTier(.lowest)
        await caller.setSending(.audio, isEnabled: false)
        await caller.setHeld(true)
        try await caller.makeOffer(restartsICE: true)
        await caller.receive(.sample(Lines.hostIPv6 + " ufrag zebra"))
        await caller.close()
        await callee.close()

        let category = "rtc.session"
        expectEntry(.info, category, "made an offer")
        expectEntry(.info, category, "gathers while it rings")
        expectEntry(.info, category, "made its provisional answer")
        expectEntry(.info, category, "was accepted")
        expectEntry(.info, category, "took the other side's provisional answer")
        expectEntry(.info, category, "took the other side's answer")
        expectEntry(.info, category, "made its answer")
        expectEntry(.info, category, "made an offer that restarts ICE")
        expectEntry(.debug, category, "gathers again for an ICE restart")
        expectEntry(.debug, category, "keeps a remote candidate until its ICE generation's description")
        expectEntry(.info, category, "is held")
        expectEntry(.info, category, "selected a direct IPv6 pair")
        expectEntry(.info, category, "is connected")
        expectEntry(.info, category, "opens a data channel")
        expectEntry(.debug, category, "sent 2 bytes on a data channel")
        expectEntry(.debug, category, "left out a host IPv6 candidate (link-local)")
        expectEntry(.debug, category, "sends voice at")
        expectEntry(.debug, category, "reads its quality: path direct")
        expectEntry(.debug, category, "added a remote relay IPv4 candidate")
        expectEntry(.debug, category, "has that remote candidate already")
        expectEntry(.notice, category, "moves to the lowest tier")
        expectEntry(.notice, category, "pauses its video at the lowest tier")
        expectEntry(.info, category, "turned audio sending off")
        expectEntry(.info, category, "closed")
        expectNothingPersonal()
    }

    @Test("An ICE restart logs on both sides, and a replaced generation's late candidate is dropped")
    func restartsLog() async throws {
        let caller = session(.caller)
        let callee = session(.callee(.contact))
        try await caller.receive(callee.answer(caller.offer()))
        let firstFragment = try #require(await caller.remoteUsernameFragment)
        try await caller.receive(callee.answer(caller.offer(restartsICE: true)))
        await caller.receive(.sample(Lines.hostIPv6 + " ufrag \(firstFragment)"))
        await caller.close()
        await callee.close()

        let category = "rtc.session"
        expectEntry(.info, category, "answers an offer that restarts ICE")
        expectEntry(.debug, category, "takes the other side's new ICE generation")
        expectEntry(.debug, category, "dropped a remote candidate of a past ICE generation")
        expectNothingPersonal()
    }

    @Test("A stranger's call logs that it waits; bad input and failures log as warnings and errors")
    func sessionDecisionsAndFailures() async throws {
        let stranger = session(.callee(.stranger))
        #expect(await stranger.prepareWhileRinging() == false)
        let offer = try await session(.caller).offer()
        try await stranger.receive(offer)
        await #expect(throws: RTCError.notAccepted) { try await stranger.makeOffer() }
        await #expect(throws: RTCError.invalidDescription) {
            try await stranger.receive(SessionDescription(kind: .answer, sdp: "zebra"))
        }
        await #expect(throws: RTCError.invalidDescription) {
            try await session(.caller).receive(SessionDescription(kind: .answer, sdp: SDP.voiceOffer))
        }

        let failing = session(.caller)
        engine.failNext(.makePeerConnection, with: .engineFailed(code: 7))
        await #expect(throws: RTCError.engineFailed(code: 7)) { try await failing.makeOffer() }
        engine.failNext(.addTrack, with: .engineFailed(code: 6))
        await #expect(throws: RTCError.engineFailed(code: 6)) { try await failing.makeOffer() }
        try await failing.makeOffer()
        let connection = try #require(engine.connections.last)
        connection.emit(.connectionStateChanged(.connecting))
        var events = failing.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connecting) }
        try await failing.recover()
        connection.emit(.connectionStateChanged(.failed))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.failed) }
        engine.failNext(.makeOffer, with: .engineFailed(code: 8))
        await #expect(throws: RTCError.engineFailed(code: 8)) { try await failing.recover() }
        let crossing = try await session(.caller).offer()
        await #expect(throws: RTCError.invalidDescription) { try await failing.receive(crossing) }

        let category = "rtc.session"
        expectEntry(.info, category, "gathers nothing before it's accepted: the caller is a stranger")
        expectEntry(.info, category, "holds the offer until the call is accepted")
        expectEntry(.warning, category, "refused to offer before its call is accepted")
        expectEntry(.warning, category, "turned away a description it can't take")
        expectEntry(.warning, category, "turned away an answer to no offer")
        expectEntry(.error, category, "couldn't make its connection: RTCError.engineFailed 7")
        expectEntry(.error, category, "couldn't set up its tracks and channels: RTCError.engineFailed 6")
        expectEntry(.warning, category, "recovers, attempt 1: renegotiate")
        expectEntry(.error, category, "is failed")
        expectEntry(.warning, category, "turned away an offer that crossed its own")
        expectEntry(.warning, category, "recovers, attempt 2: restart ICE")
        expectEntry(.error, category, "couldn't make an offer: RTCError.engineFailed 8")
        expectNothingPersonal()
    }

    @Test("A recovery that lets a new pair settle says so")
    func recoveryWaitLogs() async throws {
        let clock = ManualClock()
        let caller = PeerSession(
            engine: engine, role: .caller, policy: ICEPolicy(bundlesCandidates: false), clock: clock, log: log
        )
        try await caller.makeOffer()
        let connection = try #require(engine.connections.last)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.pairSelected(engine.selectedPair))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }
        let recovery = Task { try await caller.recover() }
        await clock.waitForSleepers(count: 1)
        #expect(try await caller.recover() == false)
        connection.emit(.connectionStateChanged(.connected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        clock.advance(by: .seconds(3))
        _ = try await recovery.value

        expectEntry(.debug, "rtc.session", "lets its new pair settle for 3.0 seconds before it recovers")
        expectEntry(.debug, "rtc.session", "connected while its pair settled: nothing to recover")
        expectEntry(.debug, "rtc.session", "is recovering already")
        expectNothingPersonal()
    }

    // MARK: Audio and the example

    @Test("Call audio logs its steps and decisions under rtc.audio")
    func callAudioLogs() async {
        let audioSession = InMemoryCallAudioSession()
        audioSession.failNext(.configure, with: .audioSessionFailed(code: 1))
        let audio = CallAudio(session: audioSession, activation: .byApp, log: log)
        await audio.start(isVideo: true)
        await audio.handle(.interruptionBegan)
        await audio.handle(.interruptionEnded(shouldResume: false))
        await audio.handle(.interruptionEnded(shouldResume: true))
        await audio.handle(.routeChanged(.oldDeviceUnavailable, AudioRoute(outputs: [.receiver])))
        await audio.handle(.mediaServicesReset)
        audioSession.failNext(.setSpeaker, with: .audioSessionFailed(code: 2))
        _ = try? await audio.selectOutput(.receiver)
        _ = try? await audio.selectOutput(.car)
        audioSession.setInputs([.builtInMicrophone, .car])
        audioSession.failNext(.setPreferredInput, with: .audioSessionFailed(code: 3))
        _ = try? await audio.selectOutput(.car)
        await audio.stop()
        await audio.stop()

        let category = "rtc.audio"
        expectEntry(.info, category, "Call audio starts, video true")
        expectEntry(.error, category, "Couldn't set the audio session up: RTCError.audioSessionFailed 1")
        expectEntry(.notice, category, "A video call's sound goes to the speaker, from receiver")
        expectEntry(.warning, category, "Call audio was interrupted")
        expectEntry(.notice, category, "stays off after the interruption")
        expectEntry(.info, category, "Call audio resumes after the interruption")
        expectEntry(.debug, category, "The audio route changed for oldDeviceUnavailable to receiver")
        expectEntry(.warning, category, "Media services reset")
        expectEntry(.info, category, "The call's sound goes to the receiver")
        expectEntry(.warning, category, "Couldn't turn the speaker off: RTCError.audioSessionFailed 2")
        expectEntry(.warning, category, "The call's sound can't go to the car: there's none")
        expectEntry(.warning, category, "Couldn't have the call go through the car: RTCError.audioSessionFailed 3")
        expectEntry(.info, category, "Call audio stops")
        expectEntry(.debug, category, "Call audio isn't on: nothing to stop")
        expectNothingPersonal()
    }

    @Test("The example logs the call's course under rtc.example")
    func exampleLogs() async throws {
        _ = try await LoopbackCall.run(clock: ManualClock(), log: log)
        expectEntry(.info, "rtc.example", "The loopback call starts")
        expectEntry(.debug, "rtc.example", "sent its offer, and the callee accepted")
        expectEntry(.debug, "rtc.example", "connected, and its channel opened")
        expectEntry(.info, "rtc.example", "carried 5 bytes")
        expectEntry(.info, "rtc.example", "The loopback call ended")
        expectNothingPersonal()
    }

    // MARK: Sources

    @Test("Each logging type sets its category, and every source is listed as logging or silent")
    func everySourceIsAccountedFor() throws {
        for (path, category) in LogCoverage.categories {
            #expect(try LogCoverage.source(path).contains("category = \"\(category)\""), "\(path)")
        }
        for (path, reason) in LogCoverage.silent {
            #expect(!LogCoverage.logs(try LogCoverage.source(path)), "\(path) logs, though it's listed as \(reason)")
        }
        let listed = Set(LogCoverage.categories.keys).union(LogCoverage.silent.keys)
        let enumerator = FileManager.default.enumerator(at: LogCoverage.sources, includingPropertiesForKeys: nil)
        let base = LogCoverage.sources.standardizedFileURL.path() + "/"
        var unlisted: [String] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == "swift" else { continue }
            let path = String(url.standardizedFileURL.path().dropFirst(base.count))
            if !listed.contains(path), !path.hasPrefix("Organisms/PeerSession+") {
                unlisted.append(path)
            }
        }
        #expect(unlisted == [])
    }
}
