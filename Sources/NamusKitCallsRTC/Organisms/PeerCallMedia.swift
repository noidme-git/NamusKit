import Foundation
import NamusKitCalls
import NamusKitCore
import NamusKitRTC

/// A call's media over WebRTC, as NamusKitCalls' `CallCenter` drives it: one `PeerSession` a call, and the call's
/// audio. It's also the `CallMediaService` a call screen calls, to move the sound and turn the camera on and off.
///
/// Give it to the center as its media engine. The center owns each call's media from first to last: it prepares the
/// session of a call that rings here as the call comes in, starts a call's media as the other side starts ringing or as
/// a call that came in is answered, and stops it as the call ends, answered or not, so no session outlives a call the
/// center holds. The media makes the offer or the answer. The app's signalling carries what comes out of ``signals()``
/// to the other side, in order, and hands what comes from there to the media's `receive(_:for:)` methods. A
/// ``CallConnectionReporter`` tells the center when each call's media connects and drops.
///
/// ```swift
/// let audio = CallAudio(session: SystemCallAudioSession(), activation: .bySystem, log: log)
/// let media = PeerCallMedia(engine: engine, policy: policy, audio: audio, trust: { call in
///     await contacts.contains(call.handle) ? .contact : .stranger
/// }, log: log)
/// let center = CallCenter(system: CallKitSystem(configuration: configuration), media: media, log: log)
/// // An offer comes in with the app's signalling: the center has the media ready before it returns.
/// _ = try await center.reportIncomingCall(IncomingCall(id: callID, handle: handle))
/// try await media.receive(offer, for: callID)
/// ```
///
/// A caller's call whose connection drops recovers by itself: a new offer comes out of ``signals()``, and another after
/// the recovery policy's wait, until the call is connected again or ends. A callee's waits for the caller's offer;
/// when the callee's app sees a drop the caller's doesn't, it asks the caller over its signalling, and the caller's app
/// calls ``recover(_:)``.
///
/// It reads each session's signals and events itself: read ``signals()`` and ``events()`` instead. It logs under
/// "calls-rtc.media", with call identifiers redacted; each call's session writes under "rtc.session".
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

    /// Something that happened to a call's media, as its session reports it.
    public enum Event: Sendable, Hashable {
        /// The call's connection changed: it connected, dropped, or closed as the call's media stopped.
        case connectionStateChanged(ConnectionState, callID: UUID)
        /// ICE selected a pair to carry the call's media: the first, or a new one as the connection moves.
        case pairSelected(CandidatePair, callID: UUID)
        /// One of the call's data channels opened or closed.
        case dataChannelChanged(label: String, isOpen: Bool, callID: UUID)
        /// A message came on one of the call's data channels.
        case dataReceived(Data, label: String, callID: UUID)

        /// The call it happened to.
        public var callID: UUID {
            switch self {
            case .connectionStateChanged(_, let callID), .pairSelected(_, let callID),
                 .dataChannelChanged(_, _, let callID), .dataReceived(_, _, let callID):
                callID
            }
        }
    }

    let engine: any PeerConnectionEngine
    let policy: ICEPolicy
    let preferences: CodecPreferences
    let recovery: RecoveryPolicy
    /// The calls' audio session, which ``audioOutputs()`` and ``selectAudioOutput(_:)`` read and move.
    let audio: CallAudio?
    private let trust: @Sendable (Call) async -> PeerTrust
    /// The clock every call's session reads and waits on: they only compare their own readings.
    let stopwatch: Stopwatch
    /// The log the sessions are given, which they write under their own category.
    let sessionLog: Log
    let log: Log
    var sessions: [UUID: PeerSession] = [:]
    var videoCalls: Set<UUID> = []
    var startedCalls: Set<UUID> = []
    var forwarding: [UUID: [Task<Void, Never>]] = [:]
    /// The recovery of each caller's call whose connection dropped, until it's back or the call ends; read by tests.
    var recoveries: [UUID: Task<Void, Never>] = [:]
    /// The number of the loop reading ``signals()``, until it stops or a newer one takes over.
    var signalReader: UInt64?
    /// The reading loop's waits for a signal to come; read by tests.
    var signalWaits: [CheckedContinuation<Void, Never>] = []
    /// Signals no loop has taken yet, oldest first: a loop takes each only as it asks for the next.
    var unreadSignals: [Signal] = []
    /// The open streams of ``events()``, by number; read by tests.
    var eventReaders: [UInt64: AsyncStream<Event>.Continuation] = [:]
    var lastReaderID: UInt64 = 0

    /// Creates a call's media.
    ///
    /// - Parameters:
    ///   - engine: The WebRTC engine.
    ///   - policy: The servers ICE asks, the order of candidates, and what a ringing call may do.
    ///   - preferences: The codec tier and the decoder's extensions every call starts with.
    ///   - recovery: How each call's connection recovers.
    ///   - audio: The calls' audio session, or nil when the app runs it itself.
    ///   - trust: Who a call that rings here is from, as the app knows its people: a contact's call may gather and
    ///     connect while it rings, if the policy lets it; a stranger's learns nothing of this device before it's
    ///     answered. Every call is a stranger's by default. Keep it quick: the call's other media waits for it.
    ///   - clock: The clock that times gathering and recovery.
    ///   - log: Where it writes, under "calls-rtc.media"; each call's session writes under "rtc.session".
    public init(
        engine: any PeerConnectionEngine,
        policy: ICEPolicy = ICEPolicy(),
        preferences: CodecPreferences = CodecPreferences(),
        recovery: RecoveryPolicy = .standard,
        audio: CallAudio? = nil,
        trust: @escaping @Sendable (Call) async -> PeerTrust = { _ in .stranger },
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.engine = engine
        self.policy = policy
        self.preferences = preferences
        self.recovery = recovery
        self.audio = audio
        self.trust = trust
        stopwatch = Stopwatch(clock)
        sessionLog = log
        var log = log
        log.category = "calls-rtc.media"
        self.log = log
    }

    deinit {
        for task in forwarding.values.joined() {
            task.cancel()
        }
        for task in recoveries.values {
            task.cancel()
        }
        // No signalling loop waits: a waiting loop holds the media.
        for continuation in eventReaders.values {
            continuation.finish()
        }
    }

    // MARK: Streams

    /// What the app's signalling carries to the other side, each call's in the order it must arrive: a stream for the
    /// one loop that sends them.
    ///
    /// The loop takes each signal only as it asks for the next, so a loop that stops, such as when the app's connection
    /// to its server drops, loses no more than the signal it took last: the rest wait for the next loop, except a
    /// stopped call's. Each call of this method makes a new stream and ends the one before, so a stopped loop is
    /// replaced by calling it again. A stream ends too when the task iterating it is cancelled. A loop that waits
    /// holds the media, so cancel its task to release the media.
    public func signals() -> AsyncStream<Signal> {
        lastReaderID &+= 1
        let id = lastReaderID
        signalReader = id
        // A loop before that waits wakes to find a newer one reading, and ends.
        wakeSignalReader()
        log.debug("A signalling loop reads the signals, \(unreadSignals.count) waiting")
        return AsyncStream(
            unfolding: { [weak self] in await self?.nextSignal(for: id) },
            onCancel: { [weak self] in Task { await self?.signalReaderEnded(id) } }
        )
    }

    /// A stream of what happens to every call's media from now on: connections, the pairs ICE selects, and data
    /// channels opening, closing and bringing messages. A ``CallConnectionReporter`` reads one.
    ///
    /// Each call of this method makes a stream of its own; a stream ends when the task iterating it is cancelled, or
    /// when the media is released.
    public func events() -> AsyncStream<Event> {
        let (stream, continuation) = AsyncStream.makeStream(of: Event.self)
        lastReaderID &+= 1
        let id = lastReaderID
        eventReaders[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { await self?.eventReaderEnded(id) }
        }
        log.debug("Started a stream of media events: \(eventReaders.count) open")
        return stream
    }

    // MARK: Calls

    /// The session of a live call, to open a data channel and send on it, read its quality or move its tier; nil once
    /// the call's media stopped. What its data channels bring comes out of ``events()``. Change its video with
    /// ``setVideo(_:for:)``, and its hold and mute through the center.
    public func session(for callID: UUID) -> PeerSession? {
        sessions[callID]
    }

    /// Takes an offer or answer for a call from the other side; the answer it calls for, if any, comes out of
    /// ``signals()``.
    ///
    /// - Throws: `RTCError.sessionNotFound` when the call has no session: one that came in gets its session as the
    ///   center reports it. The session's errors.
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

    /// Gets a call's lost connection going again now, as when the other side asks for it; the offer that takes, if
    /// any, comes out of ``signals()`` (`PeerSession.recover()`). A caller's call recovers by itself as it drops.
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

    /// A call rings here: its session is made, as a contact's or a stranger's as `trust` says, and gathers now if the
    /// policy lets the call gather while it rings. Preparing it again does nothing.
    public func prepare(_ call: Call) async {
        guard call.direction == .incoming else {
            log.debug("Call \(redacted: call.id) doesn't ring here: nothing to prepare")
            return
        }
        guard sessions[call.id] == nil else {
            log.debug("Call \(redacted: call.id) rings already")
            return
        }
        let peer = await trust(call)
        guard sessions[call.id] == nil else {
            log.debug("Call \(redacted: call.id) rings already")
            return
        }
        log.info("Call \(redacted: call.id) rings from a \(public: peer.logName)")
        let session = makeSession(call.id, role: .callee(peer), hasVideo: call.hasVideo)
        await session.prepareWhileRinging()
    }

    /// Starts a call's media: the caller's offer as the other side starts ringing, or the answer as a call that came in
    /// is answered. A call that came in without being prepared first is taken as a stranger's.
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
                log.notice("Call \(redacted: call.id) wasn't prepared as it rang: it's taken as a stranger's")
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

    /// Stops a call's media, started or only prepared, and closes its session; its signals that no loop took yet are
    /// dropped.
    public func stop(_ call: Call) async {
        unreadSignals.removeAll { $0.callID == call.id }
        guard let session = sessions.removeValue(forKey: call.id) else {
            log.debug("Call \(redacted: call.id) has no media to stop")
            return
        }
        videoCalls.remove(call.id)
        startedCalls.remove(call.id)
        recoveries.removeValue(forKey: call.id)?.cancel()
        log.info("Stopping the media of call \(redacted: call.id)")
        await session.close()
        for task in forwarding.removeValue(forKey: call.id) ?? [] {
            task.cancel()
        }
        publish(.connectionStateChanged(.closed, callID: call.id))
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
}
