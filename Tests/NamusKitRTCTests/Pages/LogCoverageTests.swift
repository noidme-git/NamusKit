import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitRTC

/// Every operation in this kit that does I/O, changes state, decides or fails writes to the log it's given: at the
/// level docs/KITS.md sets, under its type's category, and never with an address, a candidate line, a description's
/// text, a label the app passed in, or a call's identifier in the clear.
///
/// The tests drive sessions, call media, call audio, the reporter and the example, so they sit with the pages.
/// ``SystemCallAudioSession`` talks to AVAudioSession, on iOS only: here only that its source sets its category.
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
        media: Set<MediaKind> = [.audio],
        clock: some Clock<Duration> = ImmediateClock()
    ) -> PeerSession {
        PeerSession(engine: engine, role: role, media: media, clock: clock, log: log)
    }

    // MARK: Sessions

    @Test("A call's sessions log each step, decision and failure under rtc.session")
    func sessionsLog() async throws {
        let caller = session(.caller, media: [.audio, .video])
        try await caller.openDataChannel(DataChannelConfiguration(label: "zebra-channel"))
        let offer = try await caller.makeOffer()
        let callee = session(.callee(.contact))
        await callee.prepareWhileRinging()
        let provisional = try #require(try await callee.receive(offer))
        _ = try await caller.receive(provisional)
        _ = try await callee.accept()
        var events = caller.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        try await caller.send(Data([1, 2]), on: "zebra-channel")
        _ = try await caller.quality()
        await caller.receive(.sample(Lines.relay))
        await caller.receive(.sample(Lines.relay))
        await caller.setTier(.lowest)
        await caller.setSending(.audio, isEnabled: false)
        await caller.close()
        await callee.close()

        let category = "rtc.session"
        expectEntry(.info, category, "made an offer")
        expectEntry(.info, category, "gathers while it rings")
        expectEntry(.info, category, "made a provisional answer")
        expectEntry(.info, category, "was accepted")
        expectEntry(.info, category, "took the other side's provisional answer")
        expectEntry(.info, category, "selected a direct IPv6 pair")
        expectEntry(.info, category, "is connected")
        expectEntry(.info, category, "opens a data channel")
        expectEntry(.debug, category, "sent 2 bytes on a data channel")
        expectEntry(.debug, category, "left out a host IPv6 candidate: link-local")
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

    @Test("A stranger's call logs that it waits; bad input and failures log as warnings and errors")
    func sessionDecisionsAndFailures() async throws {
        let stranger = session(.callee(.stranger))
        #expect(await stranger.prepareWhileRinging() == false)
        let offer = try await session(.caller).makeOffer()
        _ = try await stranger.receive(offer)
        await #expect(throws: RTCError.invalidDescription) {
            try await stranger.receive(SessionDescription(kind: .answer, sdp: "zebra"))
        }

        let failing = session(.caller)
        engine.failNext(.makePeerConnection, with: .engineFailed(code: 7))
        await #expect(throws: RTCError.engineFailed(code: 7)) { try await failing.makeOffer() }
        _ = try await failing.makeOffer()
        let connection = try #require(engine.connections.last)
        connection.emit(.connectionStateChanged(.connecting))
        var events = failing.events.makeAsyncIterator()
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connecting) }
        _ = try await failing.recover()
        connection.emit(.connectionStateChanged(.failed))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.failed) }
        engine.failNext(.makeOffer, with: .engineFailed(code: 8))
        await #expect(throws: RTCError.engineFailed(code: 8)) { try await failing.recover() }

        let category = "rtc.session"
        expectEntry(.notice, category, "gathers nothing before it's accepted: the caller is a stranger")
        expectEntry(.info, category, "holds the offer until the call is accepted")
        expectEntry(.warning, category, "turned away a description it can't take")
        expectEntry(.error, category, "couldn't make its connection: RTCError.engineFailed 7")
        expectEntry(.warning, category, "recovers, attempt 1: renegotiate")
        expectEntry(.warning, category, "is failed")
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
        _ = try await caller.makeOffer()
        let connection = try #require(engine.connections.last)
        var events = caller.events.makeAsyncIterator()
        connection.emit(.pairSelected(engine.selectedPair))
        connection.emit(.connectionStateChanged(.disconnected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.disconnected) }
        let recovery = Task { try await caller.recover() }
        await clock.waitForSleepers(count: 1)
        connection.emit(.connectionStateChanged(.connected))
        _ = await first(in: &events) { $0 == .connectionStateChanged(.connected) }
        clock.advance(by: .seconds(3))
        _ = try await recovery.value

        expectEntry(.debug, "rtc.session", "lets its new pair settle for 3.0 seconds before it recovers")
        expectEntry(.debug, "rtc.session", "connected while its pair settled: nothing to recover")
        expectNothingPersonal()
    }

    // MARK: Call media, audio and the reporter

    @Test("Call media logs each call's steps under rtc.call-media")
    func callMediaLogs() async throws {
        let audioSession = InMemoryCallAudioSession()
        let media = PeerCallMedia(
            engine: engine,
            audio: CallAudio(session: audioSession, activation: .byApp, log: log),
            clock: ImmediateClock(),
            log: log
        )
        let ringing = UUID()
        await media.ring(ringing, from: .contact, hasVideo: false)
        await media.ring(ringing, from: .contact, hasVideo: false)
        let unrung = Call(id: UUID(), direction: .incoming, handle: CallHandle("zebra-handle"), displayName: "Zebra")
        try await media.start(unrung)
        let outgoing = Call(id: UUID(), direction: .outgoing, handle: CallHandle("zebra-handle"))
        try await media.start(outgoing)
        await media.setHeld(true, for: outgoing)
        await media.startAudio()
        await media.stopAudio()
        await media.stop(outgoing)
        await media.stop(outgoing)
        await #expect(throws: RTCError.sessionNotFound) { try await media.recover(UUID()) }

        let category = "rtc.call-media"
        let call = redactor.redact(ringing)
        expectEntry(.info, category, "Call \(call) rings from a contact")
        expectEntry(.debug, category, "Call \(call) rings already")
        expectEntry(.notice, category, "didn't ring here first: it's taken as a stranger's")
        expectEntry(.info, category, "Starting the media of outgoing call \(redactor.redact(outgoing.id))")
        expectEntry(.debug, category, "sends its offer")
        expectEntry(.info, category, "Holding the media of call")
        expectEntry(.info, category, "Call audio starts")
        expectEntry(.info, category, "Stopping the media of call")
        expectEntry(.debug, category, "has no media to stop")
        expectEntry(.warning, category, "has no session")
        expectNothingPersonal()
    }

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
        await audio.setSpeaker(false)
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
        expectEntry(.warning, category, "Couldn't turn the speaker off: RTCError.audioSessionFailed 2")
        expectEntry(.info, category, "Call audio stops")
        expectEntry(.debug, category, "Call audio isn't on: nothing to stop")
        expectNothingPersonal()
    }

    @Test("The reporter logs each report under rtc.call-reporter")
    @MainActor
    func reporterLogs() async throws {
        let media = PeerCallMedia(engine: engine, clock: ImmediateClock())
        let center = CallCenter(system: InAppCallSystem(), media: media, clock: ManualClock())
        let call = try await center.startCall(to: CallHandle("zebra-handle"))
        let reporter = CallConnectionReporter(media: media, center: center, log: log)
        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .connected))
        reporter.report(PeerCallMedia.ConnectionChange(callID: call.id, state: .failed))

        let token = redactor.redact(call.id)
        expectEntry(.debug, "rtc.call-reporter", "Reporting call \(token) connected")
        expectEntry(.debug, "rtc.call-reporter", "Reporting call \(token) lost its connection")
        expectNothingPersonal()
    }

    @Test("The example logs the call's course under rtc.example")
    func exampleLogs() async throws {
        _ = try await LoopbackCall.run(log: log)
        expectEntry(.info, "rtc.example", "The loopback call starts")
        expectEntry(.debug, "rtc.example", "exchanged its descriptions")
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
