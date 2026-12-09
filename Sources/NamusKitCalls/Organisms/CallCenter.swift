import Foundation
import NamusKitCore
import Observation

/// Keeps an app's calls: moves each through its states, times out rings and connections, keeps one call active,
/// and keeps the system's call screen and the app's media engine in step.
///
/// The app's signalling and media stay the app's. The center is told what happens through two kinds of method:
///
/// - What the person does in the app's own screens: ``startCall(id:to:displayName:hasVideo:)``, ``answer(_:)``,
///   ``end(_:)``, ``setMuted(_:for:)``, ``setHeld(_:for:)``. These throw when the call can't do it now.
/// - What happens elsewhere: a call coming in (``reportIncomingCall(_:)``), the other side answering
///   (``reportAnswered(_:)``) or hanging up (``reportEnded(_:reason:)``), the media connecting
///   (``reportConnected(_:)``) or dropping (``reportConnectionLost(_:)``). These never throw: a report that comes
///   late or twice, as network events do, changes nothing, and one that comes early is kept. Media that connects
///   while the call still rings, as it does when the app connects before the call is answered, connects the call
///   as it's answered.
///
/// What the person does on the system's call screen comes in from the ``CallSystem`` the same way. Every change to a
/// call, the app's own included, comes out through ``calls`` and ``updates()``: watch them to send the matching
/// signal, such as telling the other side a call ended because nobody answered (see ``CallEndReason/isLocal``).
///
/// ```swift
/// let center = CallCenter(system: CallKitSystem(configuration: configuration), media: engine)
/// let call = try await center.startCall(to: CallHandle(contactID), displayName: "Sam")
/// // … the other side answers, the media connects:
/// center.reportAnswered(call.id)
/// center.reportConnected(call.id)
/// ```
///
/// Calls that ring for a VoIP push come in through a ``VoIPPushReceiver``.
@MainActor
@Observable
public final class CallCenter {
    /// The live calls, oldest first: those that have started and haven't ended.
    public internal(set) var calls: [Call] = []

    /// The center's time limits, and what it does with a second call.
    ///
    /// A change applies from then on: to the next call that comes in or starts, and to each time limit armed as a
    /// call next changes state. Time limits armed already run as they were armed.
    public var policy: Policy

    /// The system's call screen.
    let system: any CallSystem
    let media: any CallMediaEngine
    let stopwatch: Stopwatch
    let now: @Sendable () -> Date
    let log: Log
    /// What the center tells and asks the system, in order. A job waits only while the system is told of a call
    /// that came in, so nothing reaches the system about a call before the call itself; requests are handed over
    /// without waiting for the system to do them.
    let systemRequests = SerialQueue()
    /// What the center asks of the media engine, in order.
    let mediaCommands = SerialQueue()

    @ObservationIgnored var records: [UUID: Record] = [:]
    /// The calls that ended lately, newest last, so a late copy of one isn't taken for a new call.
    @ObservationIgnored var endedCalls: [Call] = []
    @ObservationIgnored var subscribers: [UInt64: AsyncStream<Call>.Continuation] = [:]
    @ObservationIgnored var lastSubscriberID: UInt64 = 0
    @ObservationIgnored var lastTimeoutID: UInt64 = 0

    /// How many ended calls the center remembers.
    static let endedCallMemory = 32

    /// A live call, with what the center keeps beside it.
    struct Record {
        var call: Call
        var machine = CallStateMachine()
        var timeout: Timeout?
        var isMediaStarted = false
    }

    /// A time limit armed for a call's state.
    struct Timeout {
        let id: UInt64
        /// When it runs out, as a time on the center's stopwatch.
        let deadline: Duration
        let task: Task<Void, Never>
    }

    /// How the system hears that a call ended.
    enum SystemNotice {
        /// The person ended it in the app: the center asks the system to end it.
        case request
        /// It ended elsewhere: the center reports it.
        case report
        /// The system knows already, or never had it.
        case none
    }

    /// Creates a center, which takes the system's actions from then on.
    ///
    /// - Parameters:
    ///   - system: The system's call screen: ``CallKitSystem`` on iOS, ``InAppCallSystem`` where there's none.
    ///   - media: The app's audio and video.
    ///   - policy: The time limits, and what happens with a second call.
    ///   - clock: The clock that times rings and connections.
    ///   - now: The date calls connect and end at.
    ///   - log: Where the center writes what happens to calls, under its own category, with their identifiers
    ///     redacted.
    public init(
        system: any CallSystem,
        media: any CallMediaEngine,
        policy: Policy = .standard,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.system = system
        self.media = media
        self.policy = policy
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "calls"
        self.log = log
        system.actionHandler = { [weak self] action in
            self?.perform(action) ?? false
        }
    }

    isolated deinit {
        for record in records.values {
            record.timeout?.task.cancel()
        }
        for continuation in subscribers.values {
            continuation.finish()
        }
    }

    // MARK: Calls

    /// The call the person is in or placing: the newest live call that isn't on hold or ringing here; nil when
    /// there's none.
    public var activeCall: Call? {
        calls.last { call in
            switch call.state {
            case .outgoingRinging, .connecting, .connected, .reconnecting: true
            default: false
            }
        }
    }

    /// The live call with the identifier `id`, or nil when there's none.
    public func call(_ id: UUID) -> Call? {
        records[id]?.call
    }

    /// A stream of every change to a call from now on, in the order they happen: its state, mute, video or name.
    ///
    /// Each update carries the whole call as it is now. A call turned away as busy, whether a push or the app's
    /// signalling brought it, comes through once, ended as ``CallEndReason/busy``, though it never rang. Each call of
    /// this method makes a stream of its own; a stream ends when the task iterating it is cancelled, or when the
    /// center is released.
    public func updates() -> AsyncStream<Call> {
        let (stream, continuation) = AsyncStream.makeStream(of: Call.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        continuation.onTermination = { [weak self] _ in
            Task { @MainActor in
                self?.subscribers[id] = nil
            }
        }
        return stream
    }

    // MARK: What the person does

    /// Starts a call from this device, which rings until the other side answers, declines or the ring times out.
    ///
    /// The call goes to the system's call screen, and its media starts, so its offer can go. With call waiting, the
    /// call under way is put on hold or ended, as the policy says.
    ///
    /// - Parameters:
    ///   - id: The call's identifier, the same on the system's call screen and in the app's signalling: pass one the
    ///     app's server or signalling gave the call, or leave the default for a new one.
    ///   - handle: Who to call, as the system's recent calls keep them.
    ///   - displayName: The name the call screen shows, or nil to show the handle.
    ///   - hasVideo: Whether it's a video call.
    /// - Returns: The call as it is once the system has started it: ringing, or ended when it ended meanwhile.
    /// - Throws: ``CallError/callAlreadyExists`` when a call with `id` is live or ended lately, ``CallError/busy``
    ///   when the policy doesn't allow another call now, and the system's refusal, such as
    ///   ``CallError/systemRefused(code:)``; the call then ends as ``CallEndReason/failed``.
    public func startCall(
        id: UUID = UUID(),
        to handle: CallHandle,
        displayName: String? = nil,
        hasVideo: Bool = false
    ) async throws(CallError) -> Call {
        guard records[id] == nil, !hasEnded(id) else {
            log.notice("A call wasn't started: call \(redacted: id) exists already")
            throw .callAlreadyExists
        }
        guard !isBusy else {
            log.notice("A call wasn't started: busy in another")
            throw .busy
        }
        let call = Call(id: id, direction: .outgoing, handle: handle, displayName: displayName, hasVideo: hasVideo)
        records[id] = Record(call: call)
        let ringing = try transition(id, .dialed)
        let started: Result<Void, CallError> = await withCheckedContinuation { continuation in
            // The new call goes to the system before the others make way, so audio never stops between them.
            request(.start(ringing)) { continuation.resume(returning: $0) }
            makeWay(for: id)
        }
        if case .failure(let error) = started {
            log.warning("The system didn't start call \(redacted: id): \(error)")
            end(id, reason: .failed, system: .none)
            throw error
        }
        startMedia(id)
        return latest(id) ?? ringing
    }

    /// Answers a call ringing here: it connects, and its media starts.
    ///
    /// With call waiting, the call under way is put on hold or ended first, as the policy says.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live, and
    ///   ``CallError/invalidTransition(from:event:)`` for one that isn't ringing here.
    public func answer(_ id: UUID) throws(CallError) {
        try answerCall(id, requestingSystem: true)
    }

    /// Ends a call: hangs up, cancels a call ringing at the other end, or declines one ringing here.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func end(_ id: UUID) throws(CallError) {
        guard let call = records[id]?.call else { throw missingCallError(id) }
        end(id, reason: Self.localEndReason(for: call), system: .request)
    }

    /// Mutes or unmutes this device's microphone in a call. Doing what's done already does nothing.
    ///
    /// A call muted before its media starts starts muted.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setMuted(_ isMuted: Bool, for id: UUID) throws(CallError) {
        guard records[id] != nil else { throw missingCallError(id) }
        guard mute(id, isMuted) else { return }
        request(.setMuted(id, isMuted: isMuted))
    }

    /// Puts a call on hold, silent both ways, or resumes it. Doing what's done already does nothing.
    ///
    /// Resuming a call puts the active one on hold, or ends it, as the policy's call waiting says.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live, and
    ///   ``CallError/invalidTransition(from:event:)`` for one that's still ringing.
    public func setHeld(_ isOnHold: Bool, for id: UUID) throws(CallError) {
        guard let call = records[id]?.call else { throw missingCallError(id) }
        guard (call.state == .held) != isOnHold else { return }
        if isOnHold {
            try hold(id, requestingSystem: true)
        } else {
            try resume(id, requestingSystem: true)
        }
    }

    /// Marks a call as a video call or a voice call, as the system's screen shows it. The media is the app's to
    /// change.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setVideo(_ hasVideo: Bool, for id: UUID) throws(CallError) {
        try update(id) { $0.hasVideo = hasVideo }
    }

    /// Changes the name the call screens show for a call, such as a group call's as people join.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setDisplayName(_ displayName: String?, for id: UUID) throws(CallError) {
        try update(id) { $0.displayName = displayName }
    }

    // MARK: What happens elsewhere

    /// Rings a call that came in through the app's own signalling, on the system's call screen.
    ///
    /// A call that's here already, such as one a VoIP push rang first, is left as it is. A call that comes in
    /// during another rings only when the policy's call waiting allows.
    ///
    /// - Returns: The call as it is once the system has it: ringing, or ended when it ended meanwhile.
    /// - Throws: ``CallError/busy`` when the policy turns the call away, now or when a push brought it first: tell
    ///   the caller. The call comes through ``updates()`` once, ended as ``CallEndReason/busy``.
    ///   ``CallError/callEnded`` for a late copy of a call that ended otherwise. When the system won't ring it, why,
    ///   such as ``CallError/filteredByFocus``; the call then ends as ``CallEndReason/silenced`` or
    ///   ``CallEndReason/failed``.
    public func reportIncomingCall(_ incoming: IncomingCall) async throws(CallError) -> Call {
        if let call = records[incoming.id]?.call {
            return call
        }
        if let ended = latest(incoming.id) {
            throw ended.state == .ended(.busy) ? .busy : .callEnded
        }
        guard !isBusy else {
            // The system never had the call, so it isn't told.
            turnAway(incoming, reportingToSystem: false)
            throw .busy
        }
        let ringing = admit(incoming)
        let system = system
        let shown: Result<Void, CallError> = await systemRequests.run { @MainActor in
            await withCheckedContinuation { continuation in
                system.reportIncomingCall(ringing) { continuation.resume(returning: $0) }
            }
        }
        if case .failure(let error) = shown {
            systemDidNotShow(incoming.id, error)
            throw error
        }
        return latest(incoming.id) ?? ringing
    }

    /// The other side answered this device's call, which now connects, or is connected when its media came through
    /// while it rang.
    public func reportAnswered(_ id: UUID) {
        _ = try? transition(id, .remoteAnswered)
    }

    /// The call's media is through: the call is connected. A call on hold is connected when it's resumed, and one
    /// that still rings is connected as it's answered.
    ///
    /// As the call is first connected, its ``Call/connectedDate`` is set and the system's call timer starts.
    public func reportConnected(_ id: UUID) {
        _ = try? transition(id, .connected)
    }

    /// The call's media dropped: the call reconnects, with the policy's reconnect time to get its connection
    /// back. A call that still rings waits for its media to come through again.
    public func reportConnectionLost(_ id: UUID) {
        _ = try? transition(id, .connectionLost)
    }

    /// The call ended elsewhere: the other side hung up, declined or was busy, or the signalling failed.
    public func reportEnded(_ id: UUID, reason: CallEndReason) {
        end(id, reason: reason, system: .report)
    }
}

extension CallSystemAction {
    /// The action's name, for logs.
    var logName: String {
        switch self {
        case .start: "start"
        case .answer: "answer"
        case .end: "end"
        case .setHeld(_, let isOnHold): isOnHold ? "hold" : "resume"
        case .setMuted(_, let isMuted): isMuted ? "mute" : "unmute"
        case .activateAudio: "activateAudio"
        case .deactivateAudio: "deactivateAudio"
        case .reset: "reset"
        }
    }
}
