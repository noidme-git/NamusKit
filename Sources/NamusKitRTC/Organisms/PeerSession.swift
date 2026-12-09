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
    public internal(set) var connectionState = ConnectionState.new
    /// The pair carrying the media, or nil before one is selected.
    public internal(set) var pair: CandidatePair?
    /// Whether the call is accepted: always for the caller, and for a callee once ``accept()`` is called.
    public internal(set) var isAccepted: Bool
    /// How many times ``recover()`` made an offer.
    public internal(set) var recoveryAttempts = 0

    let engine: any PeerConnectionEngine
    let policy: ICEPolicy
    let recovery: RecoveryPolicy
    let stopwatch: Stopwatch
    let log: Log
    let continuation: AsyncStream<Event>.Continuation
    var tuner: DescriptionTuner
    var media: Set<MediaKind>
    var pausedMedia: Set<MediaKind> = []
    var channels: [DataChannelConfiguration] = []

    var connection: (any PeerConnection)?
    var opening: Task<Result<any PeerConnection, RTCError>, Never>?
    var eventTask: Task<Void, Never>?
    var isClosed = false

    var filter = CandidateFilter()
    var gathering: GatheringWait?
    var gatheringStartedAt: Duration?
    var lastCandidateAt: Duration?
    /// The candidates the other side has, by key; nil while a description is being prepared, as those gathered then
    /// may go in it.
    var sentCandidateKeys: Set<String>?
    var heldCandidates: [ICECandidate] = []

    var remoteDescription: SessionDescription?
    var heldOffer: SessionDescription?
    var pendingRemoteCandidates: [ICECandidate] = []
    var remoteCandidateKeys: Set<String> = []

    var hasConnected = false
    var pairSelectedAt: Duration?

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
}
