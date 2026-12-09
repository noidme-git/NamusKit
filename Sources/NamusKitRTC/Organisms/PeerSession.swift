import Foundation
import NamusKitCore

/// One call's peer connection, from the first offer to its close: what an app's signalling talks to.
///
/// A session keeps the rules a call's connection needs, so the app's code only carries what comes out of ``signals``
/// to the other side, and hands what comes from there to the session's `receive(_:)` methods:
/// - **Order.** Everything for the other side comes out of ``signals`` in the order it must arrive: each offer or
///   answer before the candidates gathered after it. Offers, answers and recoveries run one after another, never two
///   at once on one connection, however many tasks ask.
/// - **Codecs.** Every offer and answer, this side's and the other's, goes through a ``DescriptionTuner`` with the
///   session's ``CodecPreferences``, and the audio and video senders get the encodings the tier and the other side's
///   decoder call for.
/// - **Candidates.** This device's candidates are filtered (link-local addresses, the device's own address translator,
///   surplus IPv6 addresses) and signalled, devices' own addresses first. An offer or answer waits a moment to carry
///   the ones gathered so far; those gathered later follow it on their own, each once. Candidates from the other side
///   that come before its description, or before the description of their ICE generation, are kept until it's set;
///   each is added once per generation.
/// - **Ringing.** A callee's session sends nothing before the call is accepted. A contact's call may gather and connect
///   while it rings (``prepareWhileRinging()``, and a provisional answer to its offer); a stranger's offer is held, and
///   nothing about this device goes out, until ``accept()``. A provisional answer still being made when the call is
///   accepted is dropped: the final answer goes instead.
/// - **Recovery.** ``recover()`` never drops a pair that's being checked or was just selected (``RecoveryPolicy``).
/// - **Renegotiation.** The caller makes the offers: its own recoveries, and new tracks. An offer from the other side
///   that crosses one of the caller's is turned away, as WebRTC can't take it without a rollback, so a callee that
///   needs a new offer, such as for video, asks the caller for one over the app's signalling.
///
/// ```swift
/// // Both sides carry the session's signals:
/// Task {
///     for await signal in session.signals {
///         switch signal {
///         case .description(let description): try await signalling.send(description)
///         case .candidate(let candidate): try await signalling.send(candidate)
///         }
///     }
/// }
/// // The caller:
/// let session = PeerSession(engine: engine, role: .caller, policy: policy, log: log)
/// try await session.makeOffer()
/// // The callee, as the offer comes, and again as the person accepts:
/// let session = PeerSession(engine: engine, role: .callee(.contact), policy: policy, log: log)
/// try await session.receive(offer)
/// try await session.accept()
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

    /// Something for the app's signalling to carry to the other side.
    public enum Signal: Sendable, Hashable {
        /// An offer or answer of this side's.
        case description(SessionDescription)
        /// A candidate of this device's, gathered after the description before it went.
        case candidate(ICECandidate)
    }

    /// What a session reports about its connection.
    public enum Event: Sendable, Hashable {
        /// The connection's state changed.
        case connectionStateChanged(ConnectionState)
        /// ICE selected a pair to carry the media: the first, or a new one as the connection moves.
        case pairSelected(CandidatePair)
        /// A data channel opened or closed.
        case dataChannelChanged(label: String, isOpen: Bool)
        /// A message came on a data channel.
        case dataReceived(Data, label: String)
    }

    /// The most candidates taken from the other side in one ICE generation, and the most kept waiting for a
    /// description.
    public static let maximumRemoteCandidates = 64
    /// The most replaced ICE generations of the other side's whose late candidates a session knows to drop.
    static let maximumRetiredGenerations = 16

    /// The session's identifier, written redacted in its logs.
    public nonisolated let id: UUID
    /// Which side of the call the session is.
    public nonisolated let role: Role
    /// What the app's signalling carries to the other side, in the order it must arrive, from when the session is
    /// made until it closes. One consumer reads it.
    public nonisolated let signals: AsyncStream<Signal>
    /// What the session reports about its connection, from when it's made until it closes. One consumer reads it.
    public nonisolated let events: AsyncStream<Event>

    /// Where the connection stands.
    public internal(set) var connectionState = ConnectionState.new
    /// The pair carrying the media, or nil before one is selected.
    public internal(set) var pair: CandidatePair?
    /// Whether the call is accepted: always for the caller, and for a callee once ``accept()`` is called.
    public internal(set) var isAccepted: Bool
    /// Whether the call is on hold, sending nothing until it's resumed.
    public internal(set) var isHeld = false
    /// How many times ``recover()`` made an offer.
    public internal(set) var recoveryAttempts = 0

    let engine: any PeerConnectionEngine
    let policy: ICEPolicy
    let recovery: RecoveryPolicy
    let stopwatch: Stopwatch
    let log: Log
    let continuation: AsyncStream<Event>.Continuation
    let signalContinuation: AsyncStream<Signal>.Continuation
    var tuner: DescriptionTuner
    var tracks: Set<TrackKind>
    var pausedTracks: Set<TrackKind> = []
    var channels: [DataChannelConfiguration] = []

    /// Whether an offer, an answer or a description from the other side is being dealt with; the next waits in
    /// `negotiationWaiters`, first come first served.
    var isNegotiating = false
    var negotiationWaiters: [CheckedContinuation<Void, Never>] = []
    /// Whether ``accept()`` is waiting for a negotiation to finish: a provisional answer made meanwhile is dropped.
    var isAcceptPending = false
    var isRecovering = false
    /// Whether this side's offer is out, waiting for its final answer.
    var isAwaitingAnswer = false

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
    /// The username fragment of the other side's present ICE generation, from its description.
    var remoteUsernameFragment: String?
    var heldOffer: SessionDescription?
    /// The username fragments of the other side's last generations an ICE restart replaced, oldest first: their late
    /// candidates are dropped rather than kept.
    var retiredRemoteFragments: [String] = []
    /// Remote candidates waiting for a description: the first, or their generation's.
    var pendingRemoteCandidates: [ICECandidate] = []
    /// The remote candidates taken in the present generation, by key.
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
    ///   - tracks: The tracks the session sends; audio alone by default.
    ///   - id: The identifier its logs carry, redacted: a call's own, so the session's lines and the call's match.
    ///   - clock: The clock that times gathering and recovery.
    ///   - log: Where the session writes, under "rtc.session".
    public init(
        engine: any PeerConnectionEngine,
        role: Role,
        policy: ICEPolicy = ICEPolicy(),
        preferences: CodecPreferences = CodecPreferences(),
        recovery: RecoveryPolicy = .standard,
        tracks: Set<TrackKind> = [.audio],
        id: UUID = UUID(),
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.init(
            engine: engine,
            role: role,
            policy: policy,
            preferences: preferences,
            recovery: recovery,
            tracks: tracks,
            id: id,
            stopwatch: Stopwatch(clock),
            log: log
        )
    }

    /// Creates a session that reads and waits on `stopwatch`: one several sessions may share, as they only compare
    /// its readings with each other.
    package init(
        engine: any PeerConnectionEngine,
        role: Role,
        policy: ICEPolicy,
        preferences: CodecPreferences,
        recovery: RecoveryPolicy,
        tracks: Set<TrackKind>,
        id: UUID,
        stopwatch: Stopwatch,
        log: Log
    ) {
        self.engine = engine
        self.role = role
        self.policy = policy
        tuner = DescriptionTuner(preferences: preferences)
        self.recovery = recovery
        self.tracks = tracks
        self.id = id
        self.stopwatch = stopwatch
        var log = log
        log.category = "rtc.session"
        self.log = log
        isAccepted = role == .caller
        (events, continuation) = AsyncStream.makeStream()
        (signals, signalContinuation) = AsyncStream.makeStream()
    }

    deinit {
        eventTask?.cancel()
        continuation.finish()
        signalContinuation.finish()
    }
}
