import Foundation
import NamusKitCalls
import NamusKitCore

/// A call's media over WebRTC, as NamusKitCalls' `CallCenter` drives it: one ``PeerSession`` a call, and the call's
/// audio.
///
/// Give it to the center as its media engine. The center starts a call's media as the other side starts ringing, or as
/// a call that came in is answered, and the media makes the offer or the answer. The app's signalling carries what
/// comes out of ``signals`` to the other side, and hands what comes from there to ``receive(_:for:)-(SessionDescription,_)``
/// and ``receive(_:for:)-(ICECandidate,_)``. A ``CallConnectionReporter`` tells the center when each call's media
/// connects and drops.
///
/// ```swift
/// let media = PeerCallMedia(engine: engine, policy: policy, audio: CallAudio(session: SystemCallAudioSession(),
///                                                                         activation: .bySystem), log: log)
/// let center = CallCenter(system: CallKitSystem(configuration: configuration), media: media, log: log)
/// // An offer comes in with the app's signalling, from a contact:
/// await media.ring(callID, from: .contact, hasVideo: false)
/// try await media.receive(offer, for: callID)
/// _ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: handle))
/// ```
///
/// It reads each session's events itself: read ``signals`` and ``connectionChanges`` instead. It logs under
/// "rtc.call-media", with call identifiers redacted.
public actor PeerCallMedia: CallMediaEngine {
    /// Something for the app's signalling to carry to the other side of a call.
    public struct Signal: Sendable, Hashable {
        /// What a signal carries.
        public enum Content: Sendable, Hashable {
            /// An offer or answer.
            case description(SessionDescription)
            /// A candidate gathered after the description went.
            case candidate(ICECandidate)
        }

        /// The call it's for.
        public let callID: UUID
        /// What it carries.
        public let content: Content
    }

    /// A call's media connected, dropped or closed.
    public struct ConnectionChange: Sendable, Hashable {
        /// The call whose media changed.
        public let callID: UUID
        /// Where its connection stands now.
        public let state: ConnectionState
    }

    /// What the app's signalling carries to the other side, in order. One consumer reads it.
    public nonisolated let signals: AsyncStream<Signal>
    /// How each call's connection changes, in order. One consumer reads it, such as a ``CallConnectionReporter``.
    public nonisolated let connectionChanges: AsyncStream<ConnectionChange>

    private let engine: any PeerConnectionEngine
    private let audio: CallAudio?
    /// Makes a call's session with the media's engine, policies, clock and log.
    private let newSession: @Sendable (_ callID: UUID, _ role: PeerSession.Role, _ media: Set<MediaKind>) -> PeerSession
    private let log: Log
    private let signalContinuation: AsyncStream<Signal>.Continuation
    private let changeContinuation: AsyncStream<ConnectionChange>.Continuation
    private var sessions: [UUID: PeerSession] = [:]
    private var videoCalls: Set<UUID> = []
    private var forwarding: [UUID: Task<Void, Never>] = [:]

    /// Creates a call's media.
    ///
    /// - Parameters:
    ///   - engine: The WebRTC engine.
    ///   - policy: The servers ICE asks, the order of candidates, and what a ringing call may do.
    ///   - preferences: The codec tier and the decoder's extensions every call starts with.
    ///   - recovery: How each call's connection recovers.
    ///   - audio: The calls' audio session, or nil when the app runs it itself.
    ///   - clock: The clock that times gathering and recovery.
    ///   - log: Where it writes, under "rtc.call-media"; each call's session writes under "rtc.session".
    public init(
        engine: any PeerConnectionEngine,
        policy: ICEPolicy = ICEPolicy(),
        preferences: CodecPreferences = CodecPreferences(),
        recovery: RecoveryPolicy = .standard,
        audio: CallAudio? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.engine = engine
        self.audio = audio
        newSession = { callID, role, media in
            PeerSession(
                engine: engine,
                role: role,
                policy: policy,
                preferences: preferences,
                recovery: recovery,
                media: media,
                id: callID,
                clock: clock,
                log: log
            )
        }
        var log = log
        log.category = "rtc.call-media"
        self.log = log
        (signals, signalContinuation) = AsyncStream.makeStream()
        (connectionChanges, changeContinuation) = AsyncStream.makeStream()
    }

    deinit {
        for task in forwarding.values {
            task.cancel()
        }
        signalContinuation.finish()
        changeContinuation.finish()
    }

    /// The session of a live call, to add a track, open a data channel, read its quality or move its tier; nil once
    /// the call's media stopped.
    public func session(for callID: UUID) -> PeerSession? {
        sessions[callID]
    }

    /// A call from `peer` rings here: its session is made, and gathers now if the policy lets this call gather while it
    /// rings. Ringing again does nothing.
    public func ring(_ callID: UUID, from peer: PeerTrust, hasVideo: Bool) async {
        guard sessions[callID] == nil else {
            log.debug("Call \(redacted: callID) rings already")
            return
        }
        log.info("Call \(redacted: callID) rings from a \(public: peer.logName)")
        let session = makeSession(callID, role: .callee(peer), hasVideo: hasVideo)
        await session.prepareWhileRinging()
    }

    /// Takes an offer or answer for a call from the other side, and sends the answer it calls for, if any.
    ///
    /// - Throws: ``RTCError/sessionNotFound`` when the call has no session: ring it first. The session's errors.
    public func receive(_ description: SessionDescription, for callID: UUID) async throws(RTCError) {
        let session = try live(callID)
        do {
            if let answer = try await session.receive(description) {
                send(.description(answer), for: callID)
            }
        } catch {
            log.warning("Call \(redacted: callID) couldn't take the other side's \(public: description.kind.logName): \(error)")
            throw error
        }
    }

    /// Takes a candidate for a call from the other side.
    ///
    /// - Throws: ``RTCError/sessionNotFound`` when the call has no session.
    public func receive(_ candidate: ICECandidate, for callID: UUID) async throws(RTCError) {
        try await live(callID).receive(candidate)
    }

    /// Gets a call's lost connection going again, and sends the offer that takes, if any (``PeerSession/recover()``).
    ///
    /// - Throws: ``RTCError/sessionNotFound`` when the call has no session. The session's errors.
    public func recover(_ callID: UUID) async throws(RTCError) {
        let session = try live(callID)
        if let offer = try await session.recover() {
            send(.description(offer), for: callID)
        }
    }

    // MARK: CallMediaEngine

    /// Starts a call's media: the caller's offer as the other side starts ringing, or the answer as a call that came in
    /// is answered. A call that came in without ringing here first is taken as a stranger's.
    public func start(_ call: Call) async throws(RTCError) {
        let session: PeerSession
        switch call.direction {
        case .outgoing:
            log.info("Starting the media of outgoing call \(redacted: call.id), video \(call.hasVideo)")
            session = sessions[call.id] ?? makeSession(call.id, role: .caller, hasVideo: call.hasVideo)
            if call.isMuted {
                await session.setSending(.audio, isEnabled: false)
            }
            do {
                send(.description(try await session.makeOffer()), for: call.id)
            } catch {
                log.error("Call \(redacted: call.id) couldn't make its offer: \(error)")
                throw error
            }
        case .incoming:
            log.info("Starting the media of answered call \(redacted: call.id), video \(call.hasVideo)")
            if let existing = sessions[call.id] {
                session = existing
            } else {
                log.notice("Call \(redacted: call.id) didn't ring here first: it's taken as a stranger's")
                session = makeSession(call.id, role: .callee(.stranger), hasVideo: call.hasVideo)
            }
            if call.isMuted {
                await session.setSending(.audio, isEnabled: false)
            }
            do {
                if let answer = try await session.accept() {
                    send(.description(answer), for: call.id)
                }
            } catch {
                log.error("Call \(redacted: call.id) couldn't answer: \(error)")
                throw error
            }
        }
    }

    /// Stops a call's media and closes its session.
    public func stop(_ call: Call) async {
        guard let session = sessions.removeValue(forKey: call.id) else {
            log.debug("Call \(redacted: call.id) has no media to stop")
            return
        }
        videoCalls.remove(call.id)
        log.info("Stopping the media of call \(redacted: call.id)")
        await session.close()
        forwarding.removeValue(forKey: call.id)?.cancel()
        changeContinuation.yield(ConnectionChange(callID: call.id, state: .closed))
    }

    /// Mutes or unmutes this device's microphone in a call.
    public func setMuted(_ isMuted: Bool, for call: Call) async {
        guard let session = sessions[call.id] else {
            log.debug("Call \(redacted: call.id) has no media to mute")
            return
        }
        await session.setSending(.audio, isEnabled: !isMuted)
    }

    /// Holds a call, sending nothing, or resumes it.
    public func setHeld(_ isOnHold: Bool, for call: Call) async {
        guard let session = sessions[call.id] else {
            log.debug("Call \(redacted: call.id) has no media to hold")
            return
        }
        log.info("\(public: isOnHold ? "Holding" : "Resuming") the media of call \(redacted: call.id)")
        await session.setSending(.audio, isEnabled: !isOnHold && !call.isMuted)
        if videoCalls.contains(call.id) {
            await session.setSending(.video, isEnabled: !isOnHold)
        }
    }

    /// Call audio may start: the audio session, then the engine's audio unit.
    public func startAudio() async {
        log.info("Call audio starts")
        await audio?.start(isVideo: !videoCalls.isEmpty)
        await engine.setAudioEnabled(true)
    }

    /// Call audio stops: the engine's audio unit, then the audio session.
    public func stopAudio() async {
        log.info("Call audio stops")
        await engine.setAudioEnabled(false)
        await audio?.stop()
    }

    // MARK: Sessions

    private func live(_ callID: UUID) throws(RTCError) -> PeerSession {
        guard let session = sessions[callID] else {
            log.warning("Call \(redacted: callID) has no session")
            throw .sessionNotFound
        }
        return session
    }

    private func makeSession(_ callID: UUID, role: PeerSession.Role, hasVideo: Bool) -> PeerSession {
        let session = newSession(callID, role, hasVideo ? [.audio, .video] : [.audio])
        sessions[callID] = session
        if hasVideo {
            videoCalls.insert(callID)
        }
        forwarding[callID] = Task { [weak self] in
            for await event in session.events {
                guard let media = self else { return }
                await media.forward(event, for: callID)
            }
        }
        return session
    }

    private func forward(_ event: PeerSession.Event, for callID: UUID) {
        switch event {
        case .candidate(let candidate):
            send(.candidate(candidate), for: callID)
        case .connectionStateChanged(let state):
            guard state != .closed || sessions[callID] != nil else { return }
            changeContinuation.yield(ConnectionChange(callID: callID, state: state))
        case .pathChanged, .dataChannelChanged, .dataReceived:
            break
        }
    }

    private func send(_ content: Signal.Content, for callID: UUID) {
        let kind = switch content {
        case .description(let description): description.kind.logName
        case .candidate: "candidate"
        }
        log.debug("Call \(redacted: callID) has a \(public: kind) to send")
        signalContinuation.yield(Signal(callID: callID, content: content))
    }
}
