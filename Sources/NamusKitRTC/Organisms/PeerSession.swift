import Foundation
import NamusKitCore

/// One call's peer connection, from the first offer to its close: what an app's signalling talks to.
///
/// A session keeps the rules a call's connection needs, so the app's code only carries descriptions and candidates
/// between the two sides:
/// - **Codecs.** Every offer and answer, this side's and the other's, goes through a ``DescriptionTuner`` with the
///   session's ``CodecPreferences``, and the audio and video senders get the encodings the tier and the other side's
///   decoder call for.
/// - **Candidates.** This device's candidates are filtered (link-local addresses, the device's own address translator,
///   surplus IPv6 addresses) and put in the ``ICEPolicy``'s order. An offer or answer waits a moment to carry the ones
///   gathered so far; those gathered later come out of ``events`` on their own, each once. Candidates from the other
///   side that come before its description are kept until it's set, and each is added once.
/// - **Ringing.** A callee's session sends nothing before the call is accepted. A contact's call may gather and connect
///   while it rings (``prepareWhileRinging()``, and a provisional answer to its offer); a stranger's offer is held, and
///   nothing about this device goes out, until ``accept()``.
/// - **Recovery.** ``recover()`` never drops a pair that's being checked or was just selected (``RecoveryPolicy``).
///
/// ```swift
/// // The caller:
/// let session = PeerSession(engine: engine, role: .caller, policy: policy, log: log)
/// try await signalling.send(session.makeOffer())
/// // The callee, as the offer comes:
/// let session = PeerSession(engine: engine, role: .callee(.contact), policy: policy, log: log)
/// if let answer = try await session.receive(offer) { try await signalling.send(answer) }  // provisional
/// // … the person accepts:
/// if let answer = try await session.accept() { try await signalling.send(answer) }
/// // Both sides:
/// for await event in session.events {
///     if case .candidate(let candidate) = event { try await signalling.send(candidate) }
/// }
/// ```
///
/// It logs under "rtc.session", with the session's identifier redacted, and never an address, a candidate line or a
/// description's text.
public actor PeerSession {
    /// Which side of a call a session is.
    public enum Role: Sendable, Hashable {
        /// The side that calls, and makes the first offer.
        case caller
        /// The side that's called, by someone it knows or not.
        case callee(PeerTrust)
    }

    /// What a session reports.
    public enum Event: Sendable, Hashable {
        /// A candidate of this device's for the other side: send it with the app's signalling.
        case candidate(ICECandidate)
        /// The connection's state changed.
        case connectionStateChanged(ConnectionState)
        /// The media's path changed: the first pair, or a new one as the connection moves.
        case pathChanged(CandidatePair)
        /// A data channel opened or closed.
        case dataChannelChanged(label: String, isOpen: Bool)
        /// A message came on a data channel.
        case dataReceived(Data, label: String)
    }

    /// The most candidates taken from the other side in one session.
    public static let maximumRemoteCandidates = 64

    /// The session's identifier, written redacted in its logs.
    public nonisolated let id: UUID
    /// Which side of the call the session is.
    public nonisolated let role: Role
    /// What the session reports, from when it's made until it closes. One consumer reads it.
    public nonisolated let events: AsyncStream<Event>

    /// Where the connection stands.
    public private(set) var connectionState = ConnectionState.new
    /// The pair carrying the media, or nil before one is selected.
    public private(set) var pair: CandidatePair?
    /// Whether the call is accepted: always for the caller, and for a callee once ``accept()`` is called.
    public private(set) var isAccepted: Bool
    /// How many times ``recover()`` made an offer.
    public private(set) var recoveryAttempts = 0

    private let engine: any PeerConnectionEngine
    private let policy: ICEPolicy
    private let recovery: RecoveryPolicy
    private let stopwatch: Stopwatch
    private let log: Log
    private let continuation: AsyncStream<Event>.Continuation
    private var tuner: DescriptionTuner
    private var media: Set<MediaKind>
    private var pausedMedia: Set<MediaKind> = []
    private var channels: [DataChannelConfiguration] = []

    private var connection: (any PeerConnection)?
    private var opening: Task<Result<any PeerConnection, RTCError>, Never>?
    private var eventTask: Task<Void, Never>?
    private var isClosed = false

    private var filter = CandidateFilter()
    private var gathering: GatheringWait?
    private var gatheringStartedAt: Duration?
    private var lastCandidateAt: Duration?
    /// The candidates the other side has, by key; nil while a description is being prepared, as those gathered then
    /// may go in it.
    private var sentCandidateKeys: Set<String>?
    private var heldCandidates: [ICECandidate] = []

    private var remoteDescription: SessionDescription?
    private var heldOffer: SessionDescription?
    private var pendingRemoteCandidates: [ICECandidate] = []
    private var remoteCandidateKeys: Set<String> = []

    private var hasConnected = false
    private var pairSelectedAt: Duration?

    /// Creates a session. Its connection is made as it's first needed: by the first offer, by an offer from the other
    /// side, or by ``prepareWhileRinging()``.
    ///
    /// - Parameters:
    ///   - engine: The WebRTC engine that makes the connection.
    ///   - role: Which side of the call the session is.
    ///   - policy: The servers ICE asks, the order of candidates, and what a ringing call may do.
    ///   - preferences: The codec tier and the decoder's extensions.
    ///   - recovery: How the connection recovers.
    ///   - media: The tracks the session sends; audio alone by default.
    ///   - id: The identifier its logs carry, redacted: a call's own, so the session's lines and the call's match.
    ///   - clock: The clock that times gathering and recovery.
    ///   - log: Where the session writes, under "rtc.session".
    public init(
        engine: any PeerConnectionEngine,
        role: Role,
        policy: ICEPolicy = ICEPolicy(),
        preferences: CodecPreferences = CodecPreferences(),
        recovery: RecoveryPolicy = .standard,
        media: Set<MediaKind> = [.audio],
        id: UUID = UUID(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.engine = engine
        self.role = role
        self.policy = policy
        tuner = DescriptionTuner(preferences: preferences)
        self.recovery = recovery
        self.media = media
        self.id = id
        stopwatch = Stopwatch(clock)
        var log = log
        log.category = "rtc.session"
        self.log = log
        isAccepted = role == .caller
        (events, continuation) = AsyncStream.makeStream()
    }

    deinit {
        eventTask?.cancel()
        continuation.finish()
    }

    // MARK: Ringing and accepting

    /// Makes the connection of a callee's ringing call so it gathers its candidates now, if the policy lets this call
    /// gather while it rings: the call then connects the moment it's accepted.
    ///
    /// - Returns: Whether the connection gathers now. False for a stranger's call, which gathers nothing before it's
    ///   accepted, for a caller's session, and when the connection can't be made.
    @discardableResult
    public func prepareWhileRinging() async -> Bool {
        guard case .callee(let trust) = role, !isAccepted, !isClosed else {
            log.debug("Session \(redacted: id) has nothing to prepare: it isn't a ringing call's")
            return false
        }
        guard policy.mayGatherWhileRinging(for: trust) else {
            log.notice("Session \(redacted: id) gathers nothing before it's accepted: the caller is a \(public: trust.logName)")
            return false
        }
        guard connection == nil else {
            log.debug("Session \(redacted: id) has its connection already")
            return true
        }
        do {
            _ = try await openConnection(gathersAhead: true)
        } catch {
            log.error("Session \(redacted: id) couldn't prepare its connection: \(error)")
            return false
        }
        log.info("Session \(redacted: id) gathers while it rings")
        return true
    }

    /// The person accepted the call: the session starts sending, and answers the other side's offer if it held it.
    ///
    /// - Returns: The answer to send: the first for a stranger's call, whose offer was held; the final one for a
    ///   contact's call answered provisionally while it rang; nil when no offer has come yet, or for a caller.
    public func accept() async throws(RTCError) -> SessionDescription? {
        guard case .callee = role, !isClosed else {
            log.debug("Session \(redacted: id) has nothing to accept")
            return nil
        }
        guard !isAccepted else {
            log.debug("Session \(redacted: id) is accepted already")
            return nil
        }
        isAccepted = true
        log.info("Session \(redacted: id) was accepted")
        let answer: SessionDescription?
        if let offer = heldOffer {
            heldOffer = nil
            answer = try await answering(offer, as: .answer)
        } else if let connection, remoteDescription?.kind == .offer {
            answer = try await makeAnswer(on: connection, as: .answer)
        } else {
            answer = nil
        }
        await applySending()
        return answer
    }

    // MARK: Descriptions

    /// Makes an offer: the first of a call, a renegotiation, or an ICE restart.
    ///
    /// - Parameter restartsICE: Whether the offer restarts ICE, gathering new candidates on new sockets.
    /// - Returns: The offer to send, with the candidates gathered for it so far.
    public func makeOffer(restartsICE: Bool = false) async throws(RTCError) -> SessionDescription {
        guard !isClosed else { throw .connectionClosed }
        let connection = try await openConnection(gathersAhead: false)
        if restartsICE {
            startGatheringAgain()
        }
        let offer: SessionDescription
        do {
            offer = try await connection.makeOffer(restartsICE: restartsICE)
        } catch {
            log.error("Session \(redacted: id) couldn't make an offer: \(error)")
            throw error
        }
        let outgoing = try await setLocal(offer, on: connection)
        log.info("Session \(redacted: id) made an offer\(public: restartsICE ? " that restarts ICE" : "")")
        return outgoing
    }

    /// Takes a description from the other side.
    ///
    /// An offer is answered, unless it's a ringing call's that may not connect before it's accepted: a stranger's
    /// offer is held until ``accept()``. A contact's ringing call answers provisionally, so it connects while it rings.
    /// An answer, provisional or final, is set.
    ///
    /// - Returns: The answer to send, or nil.
    /// - Throws: ``RTCError/invalidDescription`` for a description that's empty, too large or not SDP, or an answer
    ///   without an offer; the engine's errors.
    public func receive(_ description: SessionDescription) async throws(RTCError) -> SessionDescription? {
        guard !isClosed else { throw .connectionClosed }
        guard description.isAcceptable else {
            log.warning("Session \(redacted: id) turned away a description it can't take")
            throw .invalidDescription
        }
        switch description.kind {
        case .offer:
            if case .callee(let trust) = role, !isAccepted, !policy.mayGatherWhileRinging(for: trust) {
                heldOffer = description
                log.info("Session \(redacted: id) holds the offer until the call is accepted")
                return nil
            }
            return try await answering(description, as: isAccepted ? .answer : .provisionalAnswer)
        case .answer, .provisionalAnswer:
            guard let connection else {
                log.warning("Session \(redacted: id) turned away an answer to no offer")
                throw .invalidDescription
            }
            try await setRemote(description, on: connection)
            log.info("Session \(redacted: id) took the other side's \(public: description.kind.logName)")
            return nil
        }
    }

    /// Takes a candidate from the other side. One that comes before the other side's description is kept until it's
    /// set; one that came before is ignored, as are any past ``maximumRemoteCandidates``.
    public func receive(_ candidate: ICECandidate) async {
        guard !isClosed else { return }
        guard !remoteCandidateKeys.contains(candidate.key) else {
            log.debug("Session \(redacted: id) has that remote candidate already")
            return
        }
        guard remoteCandidateKeys.count < Self.maximumRemoteCandidates else {
            log.warning("Session \(redacted: id) dropped a remote candidate: it has \(Self.maximumRemoteCandidates) already")
            return
        }
        remoteCandidateKeys.insert(candidate.key)
        guard let connection, remoteDescription != nil else {
            pendingRemoteCandidates.append(candidate)
            log.debug("Session \(redacted: id) keeps a remote candidate until the other side's description")
            return
        }
        await add(candidate, to: connection)
    }

    // MARK: Recovery

    /// Gets a lost connection going again, or one that didn't come up: the caller offers again, on the same ICE session
    /// while the connection is still checking pairs, with an ICE restart once it had connected or ICE has failed. It
    /// first waits for a pair selected lately to settle, and makes no offer if the connection came up meanwhile.
    ///
    /// Only the caller recovers; a callee asks the caller to, through the app's signalling. Call it again after
    /// ``RecoveryPolicy/retryDelay(afterAttempt:)`` if the connection isn't back.
    ///
    /// - Returns: The offer to send, or nil when there's nothing to recover or this side doesn't recover.
    public func recover() async throws(RTCError) -> SessionDescription? {
        guard role == .caller else {
            log.debug("Session \(redacted: id) leaves recovery to the caller")
            return nil
        }
        guard connection != nil, !isClosed, connectionState != .connected else {
            log.debug("Session \(redacted: id) has nothing to recover: it's \(public: connectionState.logName)")
            return nil
        }
        let due = stopwatch.elapsed
        let earliest = recovery.earliestRecovery(due: due, pairSelected: pairSelectedAt)
        if earliest > due {
            log.debug("Session \(redacted: id) lets its new pair settle for \(earliest - due) before it recovers")
            do {
                try await stopwatch.sleep(until: earliest)
            } catch {
                return nil
            }
            guard !isClosed, connectionState != .connected else {
                log.debug("Session \(redacted: id) connected while its pair settled: nothing to recover")
                return nil
            }
        }
        let way = recovery.recovery(hasConnected: hasConnected, iceFailed: connectionState == .failed)
        recoveryAttempts += 1
        log.warning("Session \(redacted: id) recovers, attempt \(recoveryAttempts): \(public: way.logName)")
        return try await makeOffer(restartsICE: way == .restartICE)
    }

    // MARK: Media

    /// Moves the session to another tier: the senders' encodings change now. A change of packet time reaches the other
    /// side with the next offer or answer.
    public func setTier(_ tier: QualityTier) async {
        guard tier != tuner.preferences.tier else { return }
        tuner.preferences.tier = tier
        log.notice("Session \(redacted: id) moves to the \(public: tier.logName) tier")
        await applyEncodings()
        await applySending()
    }

    /// Starts or stops sending `kind`, keeping its track: mute, or pause the video. Before a callee's call is
    /// accepted, nothing is sent either way.
    public func setSending(_ kind: MediaKind, isEnabled: Bool) async {
        if isEnabled {
            pausedMedia.remove(kind)
        } else {
            pausedMedia.insert(kind)
        }
        log.info("Session \(redacted: id) turned \(public: kind.logName) sending \(public: isEnabled ? "on" : "off")")
        await applySending()
    }

    /// Adds a track that sends `kind`, as a voice call turns into a video call. Make an offer for the other side to
    /// hear of it.
    public func addTrack(_ kind: MediaKind) async throws(RTCError) {
        guard !media.contains(kind) else { return }
        media.insert(kind)
        log.info("Session \(redacted: id) adds a \(public: kind.logName) track")
        guard let connection else { return }
        do {
            try await connection.addTrack(kind)
        } catch {
            media.remove(kind)
            log.error("Session \(redacted: id) couldn't add a \(public: kind.logName) track: \(error)")
            throw error
        }
        await applyEncodings()
        await applySending()
    }

    /// Removes the track that sends `kind`. Make an offer for the other side to hear of it.
    public func removeTrack(_ kind: MediaKind) async {
        guard media.remove(kind) != nil else { return }
        log.info("Session \(redacted: id) removes its \(public: kind.logName) track")
        await connection?.removeTrack(kind)
    }

    // MARK: Data

    /// Opens a data channel: now if the connection is made, otherwise as it's made, so the first offer carries it.
    public func openDataChannel(_ configuration: DataChannelConfiguration) async throws(RTCError) {
        guard !isClosed else { throw .connectionClosed }
        channels.append(configuration)
        log.info("Session \(redacted: id) opens a data channel")
        guard let connection else { return }
        do {
            try await connection.openDataChannel(configuration)
        } catch {
            log.error("Session \(redacted: id) couldn't open a data channel: \(error)")
            throw error
        }
    }

    /// Sends `data` on the open channel with `label`.
    public func send(_ data: Data, on label: String) async throws(RTCError) {
        guard let connection, !isClosed else { throw .dataChannelNotOpen }
        do {
            try await connection.send(data, on: label)
        } catch {
            log.warning("Session \(redacted: id) couldn't send \(data.count) bytes on a data channel: \(error)")
            throw error
        }
        log.debug("Session \(redacted: id) sent \(data.count) bytes on a data channel")
    }

    // MARK: Quality and closing

    /// How the call is doing now, from the connection's statistics; an empty reading before the connection is made.
    public func quality() async throws(RTCError) -> CallQuality {
        guard !isClosed else { throw .connectionClosed }
        guard let connection else { return CallQuality() }
        let entries: [StatisticsEntry]
        do {
            entries = try await connection.statistics()
        } catch {
            log.warning("Session \(redacted: id) couldn't read its statistics: \(error)")
            throw error
        }
        let quality = CallQuality(statistics: entries)
        log.debug("""
            Session \(redacted: id) reads its quality: path \(public: quality.pair?.path.logName ?? "none"), \
            round trip \(quality.roundTrip ?? .zero)
            """)
        return quality
    }

    /// Closes the connection, its tracks and channels, and finishes ``events``. Closing twice does nothing.
    public func close() async {
        guard !isClosed else { return }
        isClosed = true
        eventTask?.cancel()
        eventTask = nil
        opening?.cancel()
        heldOffer = nil
        pendingRemoteCandidates = []
        let connection = self.connection
        self.connection = nil
        await connection?.close()
        if connectionState != .closed {
            connectionState = .closed
            continuation.yield(.connectionStateChanged(.closed))
        }
        continuation.finish()
        log.info("Session \(redacted: id) closed")
    }

    // MARK: The connection

    /// The connection, made now if it isn't yet: once, however many callers wait for it.
    private func openConnection(gathersAhead: Bool) async throws(RTCError) -> any PeerConnection {
        if let connection {
            return connection
        }
        let task: Task<Result<any PeerConnection, RTCError>, Never>
        if let opening {
            task = opening
        } else {
            task = Task { await self.makeConnection(gathersAhead: gathersAhead) }
            opening = task
        }
        let result = await task.value
        opening = nil
        return try result.get()
    }

    private func makeConnection(gathersAhead: Bool) async -> Result<any PeerConnection, RTCError> {
        let configuration = policy.configuration(gathersAhead: gathersAhead)
        let connection: any PeerConnection
        do {
            connection = try await engine.makePeerConnection(configuration)
        } catch {
            log.error("Session \(redacted: id) couldn't make its connection: \(error)")
            return .failure(error)
        }
        guard !isClosed else {
            await connection.close()
            return .failure(.connectionClosed)
        }
        if let existing = self.connection {
            await connection.close()
            return .success(existing)
        }
        self.connection = connection
        gathering = GatheringWait(iceServers: configuration.iceServers, isPooled: gathersAhead)
        gatheringStartedAt = gathersAhead ? stopwatch.elapsed : nil
        eventTask = Task { [weak self] in
            for await event in connection.events {
                guard let session = self else { return }
                await session.handle(event)
            }
        }
        log.debug("""
            Session \(redacted: id) made its connection with \(configuration.iceServers.count) servers, \
            gathering ahead \(gathersAhead)
            """)
        do {
            for kind in MediaKind.allCases where media.contains(kind) {
                try await connection.addTrack(kind)
            }
            for channel in channels {
                try await connection.openDataChannel(channel)
            }
        } catch {
            log.error("Session \(redacted: id) couldn't set up its tracks and channels: \(error)")
            return .failure(error)
        }
        await applySending()
        return .success(connection)
    }

    /// Answers `offer` as `kind`.
    private func answering(_ offer: SessionDescription, as kind: SessionDescription.Kind) async throws(RTCError) -> SessionDescription {
        let connection = try await openConnection(gathersAhead: false)
        try await setRemote(offer, on: connection)
        return try await makeAnswer(on: connection, as: kind)
    }

    private func makeAnswer(on connection: any PeerConnection, as kind: SessionDescription.Kind) async throws(RTCError) -> SessionDescription {
        let answer: SessionDescription
        do {
            answer = try await connection.makeAnswer()
        } catch {
            log.error("Session \(redacted: id) couldn't make an answer: \(error)")
            throw error
        }
        let outgoing = try await setLocal(SessionDescription(kind: kind, sdp: answer.sdp), on: connection)
        log.info("Session \(redacted: id) made a \(public: kind.logName)")
        return outgoing
    }

    /// Sets this side's description, waits for the candidates it should carry, and gives it back as it goes out.
    private func setLocal(_ description: SessionDescription, on connection: any PeerConnection) async throws(RTCError) -> SessionDescription {
        let tuned = tuner.tunedLocal(description)
        sentCandidateKeys = nil
        do {
            try await connection.setLocalDescription(tuned)
        } catch {
            log.error("Session \(redacted: id) couldn't set its \(public: description.kind.logName): \(error)")
            throw error
        }
        let setAt = stopwatch.elapsed
        if gatheringStartedAt == nil {
            gatheringStartedAt = setAt
        }
        if policy.bundlesCandidates {
            await waitForCandidates(setAt: setAt)
        }
        let current = await connection.localDescription() ?? tuned
        let outgoing = withOfferedCandidates(current)
        release(sentIn: outgoing)
        return outgoing
    }

    /// Waits until the description has what the call needs, or its time is up (``GatheringWait``).
    private func waitForCandidates(setAt: Duration) async {
        while !isClosed, let gathering {
            let now = stopwatch.elapsed
            let start = gatheringStartedAt ?? setAt
            let wait = gathering.wait(
                elapsed: now - start,
                quiet: now - (lastCandidateAt ?? start),
                sinceDescription: now - setAt
            )
            guard wait > .zero else { break }
            do {
                try await stopwatch.sleep(for: min(wait, GatheringWait.settleTime))
            } catch {
                break
            }
        }
        log.debug("Session \(redacted: id) waited \(stopwatch.elapsed - setAt) for its candidates")
    }

    /// `description` with only the candidates the connection offers, in the policy's order.
    private func withOfferedCandidates(_ description: SessionDescription) -> SessionDescription {
        var document = SDPLines(description.sdp)
        var left = 0
        document.rewriteCandidates { lines in
            let candidates = lines.compactMap { try? ICECandidate(line: $0) }
            left += lines.count - candidates.count
            let offered = candidates.filter { candidate in
                let verdict = filter.verdict(for: candidate)
                if verdict != .kept {
                    left += 1
                }
                return verdict == .kept
            }
            return policy.ordered(offered).map(\.line)
        }
        if left > 0 {
            log.debug("Session \(redacted: id) left \(left) candidates out of its description")
        }
        return SessionDescription(kind: description.kind, sdp: document.text)
    }

    /// The description went out as `description`: the candidates it carries are sent, and those gathered meanwhile
    /// that it doesn't carry go on their own.
    private func release(sentIn description: SessionDescription) {
        let carried = SDPLines(description.sdp).candidateLines.compactMap { try? ICECandidate(line: $0.line) }
        var sent = Set(carried.map(\.key))
        let held = policy.ordered(heldCandidates)
        heldCandidates = []
        for candidate in held where sent.insert(candidate.key).inserted {
            continuation.yield(.candidate(candidate))
        }
        sentCandidateKeys = sent
        log.debug("Session \(redacted: id) sends \(carried.count) candidates in its description")
    }

    private func startGatheringAgain() {
        filter.startDescription()
        gathering = GatheringWait(iceServers: policy.iceServers, isPooled: false)
        gatheringStartedAt = nil
        lastCandidateAt = nil
        heldCandidates = []
        log.debug("Session \(redacted: id) gathers again for an ICE restart")
    }

    private func setRemote(_ description: SessionDescription, on connection: any PeerConnection) async throws(RTCError) {
        do {
            try await connection.setRemoteDescription(tuner.tunedRemote(description))
        } catch {
            log.error("Session \(redacted: id) couldn't set the other side's \(public: description.kind.logName): \(error)")
            throw error
        }
        remoteDescription = description
        await applyEncodings()
        let pending = pendingRemoteCandidates
        pendingRemoteCandidates = []
        if !pending.isEmpty {
            log.debug("Session \(redacted: id) adds the \(pending.count) remote candidates it kept")
        }
        for candidate in pending {
            await add(candidate, to: connection)
        }
    }

    private func add(_ candidate: ICECandidate, to connection: any PeerConnection) async {
        do {
            try await connection.addRemoteCandidate(candidate)
            log.debug("""
                Session \(redacted: id) added a remote \(public: candidate.kind.logName) \
                \(public: candidate.addressFamily?.logName ?? "hidden") candidate
                """)
        } catch {
            log.warning("Session \(redacted: id)'s connection refused a remote candidate: \(error)")
        }
    }

    /// Sets the senders' encodings for the tier and the other side's decoder, once its description is in.
    private func applyEncodings() async {
        guard let connection, let remoteDescription else { return }
        let audio = tuner.audioEncoding(for: remoteDescription)
        do {
            try await connection.setAudioEncoding(audio)
            log.debug("""
                Session \(redacted: id) sends voice at \(audio.bitrate) bps in \(audio.packetTime) packets: \
                redundant \(audio.sendsRedundantAudio), wideband \(audio.prefersWideband), \
                deep redundancy \(audio.usesDeepRedundancy)
                """)
        } catch {
            log.warning("Session \(redacted: id) couldn't set its audio encoding: \(error)")
        }
        guard media.contains(.video) else { return }
        guard let video = tuner.preferences.tier.video else {
            log.notice("Session \(redacted: id) pauses its video at the \(public: tuner.preferences.tier.logName) tier")
            return
        }
        do {
            try await connection.setVideoEncoding(video)
            log.debug("Session \(redacted: id) sends video at \(video.bitrate) bps, \(video.width)x\(video.height)")
        } catch {
            log.warning("Session \(redacted: id) couldn't set its video encoding: \(error)")
        }
    }

    /// Whether each track sends: none before a callee's call is accepted, the video not at a tier without it, and
    /// nothing the app paused.
    private func applySending() async {
        guard let connection else { return }
        for kind in MediaKind.allCases where media.contains(kind) {
            let tierAllows = kind == .audio || tuner.preferences.tier.video != nil
            await connection.setSending(kind, isEnabled: isAccepted && tierAllows && !pausedMedia.contains(kind))
        }
    }

    // MARK: Events

    private func handle(_ event: PeerConnectionEvent) {
        guard !isClosed else { return }
        switch event {
        case .candidateGathered(let candidate):
            gathered(candidate)
        case .gatheringStateChanged(let state):
            log.debug("Session \(redacted: id) gathering is \(public: state.logName)")
        case .connectionStateChanged(let state):
            guard state != connectionState else { return }
            connectionState = state
            if state == .connected {
                hasConnected = true
            }
            let level: LogLevel = switch state {
            case .connected: .info
            case .disconnected, .failed: .warning
            case .new, .connecting, .closed: .debug
            }
            log.write("Session \(redacted: id) is \(public: state.logName)", at: level)
            continuation.yield(.connectionStateChanged(state))
        case .pairSelected(let pair):
            self.pair = pair
            pairSelectedAt = stopwatch.elapsed
            log.info("""
                Session \(redacted: id) selected a \(public: pair.path.logName) \
                \(public: pair.addressFamily?.logName ?? "hidden") pair
                """)
            continuation.yield(.pathChanged(pair))
        case .dataChannelChanged(let label, let isOpen):
            log.debug("Session \(redacted: id) has a data channel \(public: isOpen ? "open" : "closed")")
            continuation.yield(.dataChannelChanged(label: label, isOpen: isOpen))
        case .dataReceived(let data, let label):
            log.debug("Session \(redacted: id) received \(data.count) bytes on a data channel")
            continuation.yield(.dataReceived(data, label: label))
        }
    }

    private func gathered(_ candidate: ICECandidate) {
        let verdict = filter.verdict(for: candidate)
        let family = candidate.addressFamily?.logName ?? "hidden"
        guard verdict == .kept else {
            log.debug("""
                Session \(redacted: id) left out a \(public: candidate.kind.logName) \(public: family) candidate: \
                \(public: verdict.logName)
                """)
            return
        }
        gathering?.add(candidate)
        lastCandidateAt = stopwatch.elapsed
        log.debug("Session \(redacted: id) gathered a \(public: candidate.kind.logName) \(public: family) candidate")
        if var sent = sentCandidateKeys {
            if sent.insert(candidate.key).inserted {
                sentCandidateKeys = sent
                continuation.yield(.candidate(candidate))
            }
        } else {
            heldCandidates.append(candidate)
        }
    }
}
