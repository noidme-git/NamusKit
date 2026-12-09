import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitRTC

/// A call's media over WebRTC, as NamusKitCalls' `CallCenter` drives it: one `PeerSession` a call, and the call's
/// audio.
///
/// Give it to the center as its media engine. The center starts a call's media as the other side starts ringing, or as
/// a call that came in is answered, and the media makes the offer or the answer. The app's signalling carries what
/// comes out of ``signals`` to the other side, in order, and hands what comes from there to the media's
/// `receive(_:for:)` methods. A ``CallConnectionReporter`` tells the center when each call's media connects and drops.
///
/// ```swift
/// let audio = CallAudio(session: SystemCallAudioSession(), activation: .bySystem, log: log)
/// let media = PeerCallMedia(engine: engine, policy: policy, audio: audio, log: log)
/// let center = CallCenter(system: CallKitSystem(configuration: configuration), media: media, log: log)
/// // An offer comes in with the app's signalling, from a contact:
/// await media.ring(callID, from: .contact, hasVideo: false)
/// try await media.receive(offer, for: callID)
/// _ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: handle))
/// ```
///
/// It reads each session's signals and events itself: read ``signals`` and ``connectionChanges`` instead. It logs
/// under "calls-rtc.media", with call identifiers redacted; each call's session writes under "rtc.session".
public actor PeerCallMedia: CallMediaEngine {
    /// Something for the app's signalling to carry to the other side of a call.
    public enum Signal: Sendable, Hashable {
        /// An offer or answer for the call.
        case description(SessionDescription, callID: UUID)
        /// A candidate for the call, gathered after the description before it went.
        case candidate(ICECandidate, callID: UUID)

        /// The call it's for.
        public var callID: UUID {
            switch self {
            case .description(_, let callID), .candidate(_, let callID): callID
            }
        }
    }

    /// A call's media connected, dropped or closed.
    public struct ConnectionChange: Sendable, Hashable {
        /// The call whose media changed.
        public let callID: UUID
        /// Where its connection stands now.
        public let state: ConnectionState

        /// Creates a change.
        public init(callID: UUID, state: ConnectionState) {
            self.callID = callID
            self.state = state
        }
    }

    /// What the app's signalling carries to the other side, each call's in the order it must arrive. One consumer
    /// reads it.
    public nonisolated let signals: AsyncStream<Signal>
    /// How each call's connection changes, in order. One consumer reads it, such as a ``CallConnectionReporter``.
    public nonisolated let connectionChanges: AsyncStream<ConnectionChange>

    private let engine: any PeerConnectionEngine
    private let policy: ICEPolicy
    private let preferences: CodecPreferences
    private let recovery: RecoveryPolicy
    private let audio: CallAudio?
    /// The clock every call's session reads and waits on: they only compare their own readings.
    private let stopwatch: Stopwatch
    /// The log the sessions are given, which they write under their own category.
    private let sessionLog: Log
    private let log: Log
    private let signalContinuation: AsyncStream<Signal>.Continuation
    private let changeContinuation: AsyncStream<ConnectionChange>.Continuation
    private var sessions: [UUID: PeerSession] = [:]
    private var videoCalls: Set<UUID> = []
    private var startedCalls: Set<UUID> = []
    private var forwarding: [UUID: [Task<Void, Never>]] = [:]

    /// Creates a call's media.
    ///
    /// - Parameters:
    ///   - engine: The WebRTC engine.
    ///   - policy: The servers ICE asks, the order of candidates, and what a ringing call may do.
    ///   - preferences: The codec tier and the decoder's extensions every call starts with.
    ///   - recovery: How each call's connection recovers.
    ///   - audio: The calls' audio session, or nil when the app runs it itself.
    ///   - clock: The clock that times gathering and recovery.
    ///   - log: Where it writes, under "calls-rtc.media"; each call's session writes under "rtc.session".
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
        self.policy = policy
        self.preferences = preferences
        self.recovery = recovery
        self.audio = audio
        stopwatch = Stopwatch(clock)
        sessionLog = log
        var log = log
        log.category = "calls-rtc.media"
        self.log = log
        (signals, signalContinuation) = AsyncStream.makeStream()
        (connectionChanges, changeContinuation) = AsyncStream.makeStream()
    }

    deinit {
        for task in forwarding.values.joined() {
            task.cancel()
        }
        signalContinuation.finish()
        changeContinuation.finish()
    }

    /// The session of a live call, to open a data channel, read its quality or move its tier; nil once the call's media
    /// stopped. Change its video with ``setVideo(_:for:)``, and its hold and mute through the center.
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

    /// Takes an offer or answer for a call from the other side; the answer it calls for, if any, comes out of
    /// ``signals``.
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session: ring it first. The session's errors.
    public func receive(_ description: SessionDescription, for callID: UUID) async throws(RTCError) {
        let session = try live(callID)
        do {
            try await session.receive(description)
        } catch {
            log.warning("Call \(redacted: callID) couldn't take the other side's description: \(error)")
            throw error
        }
    }

    /// Takes a candidate for a call from the other side.
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session.
    public func receive(_ candidate: ICECandidate, for callID: UUID) async throws(RTCError) {
        try await live(callID).receive(candidate)
    }

    /// Gets a call's lost connection going again; the offer that takes, if any, comes out of ``signals``
    /// (`PeerSession.recover()`).
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session. The session's errors.
    public func recover(_ callID: UUID) async throws(RTCError) {
        try await live(callID).recover()
    }

    /// Turns a call's video on or off: its track is added or removed, and the call's audio and hold follow. A started
    /// call's caller then offers, for the other side to hear of it; a callee asks the caller to, over the app's
    /// signalling.
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session. The session's errors.
    public func setVideo(_ hasVideo: Bool, for callID: UUID) async throws(RTCError) {
        let session = try live(callID)
        guard hasVideo != videoCalls.contains(callID) else {
            log.debug("Call \(redacted: callID) has its video \(public: hasVideo ? "on" : "off") already")
            return
        }
        log.info("Call \(redacted: callID) turns its video \(public: hasVideo ? "on" : "off")")
        if hasVideo {
            try await session.addTrack(.video)
            videoCalls.insert(callID)
        } else {
            await session.removeTrack(.video)
            videoCalls.remove(callID)
        }
        await audio?.setVideo(!videoCalls.isEmpty)
        if session.role == .caller, startedCalls.contains(callID) {
            try await session.makeOffer()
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
        case .incoming:
            log.info("Starting the media of answered call \(redacted: call.id), video \(call.hasVideo)")
            if let existing = sessions[call.id] {
                session = existing
            } else {
                log.notice("Call \(redacted: call.id) didn't ring here first: it's taken as a stranger's")
                session = makeSession(call.id, role: .callee(.stranger), hasVideo: call.hasVideo)
            }
        }
        startedCalls.insert(call.id)
        if call.isMuted {
            await session.setSending(.audio, isEnabled: false)
        }
        do {
            switch call.direction {
            case .outgoing: try await session.makeOffer()
            case .incoming: try await session.accept()
            }
        } catch {
            log.info("Call \(redacted: call.id)'s media didn't start: \(error)")
            throw error
        }
    }

    /// Stops a call's media and closes its session.
    public func stop(_ call: Call) async {
        guard let session = sessions.removeValue(forKey: call.id) else {
            log.debug("Call \(redacted: call.id) has no media to stop")
            return
        }
        videoCalls.remove(call.id)
        startedCalls.remove(call.id)
        log.info("Stopping the media of call \(redacted: call.id)")
        await session.close()
        for task in forwarding.removeValue(forKey: call.id) ?? [] {
            task.cancel()
        }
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

    /// Holds a call, sending nothing, or resumes it as it was: muted or paused tracks stay so.
    public func setHeld(_ isOnHold: Bool, for call: Call) async {
        guard let session = sessions[call.id] else {
            log.debug("Call \(redacted: call.id) has no media to hold")
            return
        }
        log.info("\(public: isOnHold ? "Holding" : "Resuming") the media of call \(redacted: call.id)")
        await session.setHeld(isOnHold)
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
        let session = PeerSession(
            engine: engine,
            role: role,
            policy: policy,
            preferences: preferences,
            recovery: recovery,
            tracks: hasVideo ? [.audio, .video] : [.audio],
            id: callID,
            stopwatch: stopwatch,
            log: sessionLog
        )
        sessions[callID] = session
        if hasVideo {
            videoCalls.insert(callID)
        }
        let signals = Task { [weak self] in
            for await signal in session.signals {
                guard let media = self else { return }
                await media.forward(signal, for: callID)
            }
        }
        let events = Task { [weak self] in
            for await event in session.events {
                guard let media = self else { return }
                await media.forward(event, for: callID)
            }
        }
        forwarding[callID] = [signals, events]
        return session
    }

    private func forward(_ signal: PeerSession.Signal, for callID: UUID) {
        switch signal {
        case .description(let description):
            log.debug("Call \(redacted: callID) sends its \(public: description.kind.logName)")
            signalContinuation.yield(.description(description, callID: callID))
        case .candidate(let candidate):
            log.debug("Call \(redacted: callID) sends a candidate")
            signalContinuation.yield(.candidate(candidate, callID: callID))
        }
    }

    private func forward(_ event: PeerSession.Event, for callID: UUID) {
        switch event {
        case .connectionStateChanged(let state):
            guard state != .closed || sessions[callID] != nil else { return }
            changeContinuation.yield(ConnectionChange(callID: callID, state: state))
        case .pairSelected, .dataChannelChanged, .dataReceived:
            break
        }
    }
}
