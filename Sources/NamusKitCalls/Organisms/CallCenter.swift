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
    public var policy: Policy {
        didSet {
            guard policy != oldValue else { return }
            log.notice("The call policy changed: \(public: policy.logDescription)")
        }
    }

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
        var media = MediaStage.none
    }

    /// How far the media engine has a call.
    enum MediaStage {
        /// The engine hasn't heard of the call.
        case none
        /// The call rings here, and its media is ready for what comes before it's answered.
        case prepared
        /// The call's media started.
        case started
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
    ///   - log: Where the center writes what happens to calls, under "calls", with call identifiers redacted and
    ///     never a handle or a name.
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
                self?.removeSubscriber(id)
            }
        }
        log.debug("Started a stream of call updates: \(subscribers.count) open")
        return stream
    }

    private func removeSubscriber(_ id: UInt64) {
        guard subscribers.removeValue(forKey: id) != nil else { return }
        log.debug("A stream of call updates ended: \(subscribers.count) open")
    }

    // MARK: What the person does

    /// Starts a call from this device, which rings until the other side answers, declines or the ring times out.
    ///
    /// The call goes to the system's call screen, and its media starts, so its offer can go. With call waiting, the
    /// call under way is put on hold or ended, as the policy says, once the system has started the new call.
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
            log.warning("Didn't start call \(redacted: id): one with its identifier exists already")
            throw .callAlreadyExists
        }
        guard !isBusy else {
            log.warning("Didn't start call \(redacted: id): busy in another")
            throw .busy
        }
        log.info("Starting call \(redacted: id), video \(hasVideo)")
        let call = Call(id: id, direction: .outgoing, handle: handle, displayName: displayName, hasVideo: hasVideo)
        records[id] = Record(call: call)
        let ringing = try transition(id, .dialed)
        let started: Result<Void, CallError> = await withCheckedContinuation { continuation in
            request(.start(ringing)) { continuation.resume(returning: $0) }
        }
        if case .failure(let error) = started {
            log.error("The system didn't start call \(redacted: id): \(error)")
            end(id, reason: .failed, system: .none)
            throw error
        }
        // The others make way only once the system has the new call, so a start it refuses changes nothing, and audio
        // never stops between the calls. A call that ended meanwhile has nothing to make way for.
        if records[id] != nil {
            makeWay(for: id)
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
        do throws(CallError) {
            try answerCall(id, requestingSystem: true)
        } catch {
            log.warning("Couldn't answer call \(redacted: id): \(error)")
            throw error
        }
        log.info("Answered call \(redacted: id)")
    }

    /// Ends a call: hangs up, cancels a call ringing at the other end, or declines one ringing here.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func end(_ id: UUID) throws(CallError) {
        guard let call = records[id]?.call else { throw refuse("end", id, missingCallError(id)) }
        log.info("Ending call \(redacted: id)")
        end(id, reason: Self.localEndReason(for: call), system: .request)
    }

    /// Mutes or unmutes this device's microphone in a call. Doing what's done already does nothing.
    ///
    /// A call muted before its media starts starts muted.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setMuted(_ isMuted: Bool, for id: UUID) throws(CallError) {
        guard records[id] != nil else { throw refuse(isMuted ? "mute" : "unmute", id, missingCallError(id)) }
        guard mute(id, isMuted) else { return }
        log.info("\(public: isMuted ? "Muted" : "Unmuted") call \(redacted: id)")
        request(.setMuted(id, isMuted: isMuted))
    }

    /// Puts a call on hold, silent both ways, or resumes it. Doing what's done already does nothing.
    ///
    /// Resuming a call puts the active one on hold, or ends it, as the policy's call waiting says.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live, and
    ///   ``CallError/invalidTransition(from:event:)`` for one that's still ringing.
    public func setHeld(_ isOnHold: Bool, for id: UUID) throws(CallError) {
        let action = isOnHold ? "hold" : "resume"
        guard let call = records[id]?.call else { throw refuse(action, id, missingCallError(id)) }
        guard (call.state == .held) != isOnHold else {
            log.debug("Call \(redacted: id) is \(public: call.state.logName) already: \(public: action) does nothing")
            return
        }
        do throws(CallError) {
            if isOnHold {
                try hold(id, requestingSystem: true)
            } else {
                try resume(id, requestingSystem: true)
            }
        } catch {
            throw refuse(action, id, error)
        }
        log.info("\(public: isOnHold ? "Put" : "Took") call \(redacted: id) \(public: isOnHold ? "on" : "off") hold")
    }

    /// Marks a call as a video call or a voice call, as the system's screen shows it. The media is the app's to
    /// change.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setVideo(_ hasVideo: Bool, for id: UUID) throws(CallError) {
        let changed: Bool
        do throws(CallError) {
            changed = try update(id) { $0.hasVideo = hasVideo }
        } catch {
            throw refuse("set the video of", id, error)
        }
        if changed {
            log.info("Call \(redacted: id) is a \(public: hasVideo ? "video" : "voice") call")
        }
    }

    /// Changes the name the call screens show for a call, such as a group call's as people join.
    ///
    /// - Throws: ``CallError/callNotFound`` or ``CallError/callEnded`` for a call that isn't live.
    public func setDisplayName(_ displayName: String?, for id: UUID) throws(CallError) {
        let changed: Bool
        do throws(CallError) {
            changed = try update(id) { $0.displayName = displayName }
        } catch {
            throw refuse("rename", id, error)
        }
        if changed {
            log.info("Changed the name call \(redacted: id) shows")
        }
    }

    /// Logs a request the center turns down, and returns its error to throw.
    private func refuse(_ action: String, _ id: UUID, _ error: CallError) -> CallError {
        log.warning("Couldn't \(public: action) call \(redacted: id): \(error)")
        return error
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

    /// The call the action is about, or nil for one about the audio session or every call.
    var callID: UUID? {
        switch self {
        case .start(let id), .answer(let id), .end(let id), .setHeld(let id, _), .setMuted(let id, _): id
        case .activateAudio, .deactivateAudio, .reset: nil
        }
    }
}
