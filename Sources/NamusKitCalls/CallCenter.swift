import Foundation
import NamusKitCore
import Observation

/// Keeps an app's calls: moves each through its states, times out rings and connections, keeps one call active,
/// and keeps the system's call screen and the app's media engine in step.
///
/// The app's signalling and media stay the app's. The center is told what happens through two kinds of method:
///
/// - What the person does in the app's own screens: ``startCall(to:displayName:hasVideo:)``, ``answer(_:)``,
///   ``end(_:)``, ``setMuted(_:for:)``, ``setHeld(_:for:)``. These throw when the call can't do it now.
/// - What happens elsewhere: a call coming in (``reportIncomingCall(_:)``), the other side answering
///   (``reportAnswered(_:)``) or hanging up (``reportEnded(_:reason:)``), the media connecting
///   (``reportConnected(_:)``) or dropping (``reportConnectionLost(_:)``). These never throw: a report that comes
///   late, twice or out of order, as network events do, changes nothing.
///
/// What the person does on the system's call screen comes in from the ``CallSystem`` the same way. Every change to a
/// call, the app's own included, comes out through ``calls`` and ``updates()``: watch them to send the matching
/// signal, such as telling the other side a call ended because nobody answered.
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
    public private(set) var calls: [Call] = []

    /// The center's time limits, and what it does with a second call.
    public let policy: Policy

    /// The system's call screen.
    let system: any CallSystem
    private let media: any CallMediaEngine
    private let timeline: Timeline
    private let now: @Sendable () -> Date
    private let log: Log
    /// What the center asks of the system, in order.
    let systemRequests = SerialQueue()
    /// What the center asks of the media engine, in order.
    let mediaCommands = SerialQueue()

    @ObservationIgnored private var records: [UUID: Record] = [:]
    /// The calls that ended lately, newest last, so a late copy of one isn't taken for a new call.
    @ObservationIgnored private var endedCalls: [Call] = []
    @ObservationIgnored private var subscribers: [UInt64: AsyncStream<Call>.Continuation] = [:]
    @ObservationIgnored private var lastSubscriberID: UInt64 = 0
    @ObservationIgnored private var lastTimeoutID: UInt64 = 0

    /// How many ended calls the center remembers.
    private static let endedCallMemory = 32

    /// A live call, with what the center keeps beside it.
    private struct Record {
        var call: Call
        var machine = CallStateMachine()
        var timeout: Timeout?
        var isMediaStarted = false
    }

    /// A time limit armed for a call's state.
    private struct Timeout {
        let id: UInt64
        /// When it runs out, as a time on the center's timeline.
        let deadline: Duration
        let task: Task<Void, Never>
    }

    /// How the system hears that a call ended.
    private enum SystemNotice {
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
        timeline = Timeline(clock)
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
    /// Each update carries the whole call as it is now. A call turned away as busy comes through once, ended,
    /// though it never rang. Each call of this method makes a stream of its own; a stream ends when the task
    /// iterating it is cancelled, or when the center is released.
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
    /// call under way is put on hold or ended first, as the policy says.
    ///
    /// - Parameters:
    ///   - handle: Who to call, as the system's recent calls keep them.
    ///   - displayName: The name the call screen shows, or nil to show the handle.
    ///   - hasVideo: Whether it's a video call.
    /// - Returns: The call as it is once the system has started it: ringing, or ended when it ended meanwhile.
    /// - Throws: ``CallError/busy`` when the policy doesn't allow another call now, and the system's refusal, such
    ///   as ``CallError/systemRefused(code:)``; the call then ends as ``CallEndReason/failed``.
    public func startCall(
        to handle: CallHandle,
        displayName: String? = nil,
        hasVideo: Bool = false
    ) async throws(CallError) -> Call {
        guard !isBusy else {
            log.notice("A call wasn't started: busy in another")
            throw .busy
        }
        let id = UUID()
        records[id] = Record(call: Call(id: id, direction: .outgoing, handle: handle, displayName: displayName, hasVideo: hasVideo))
        let ringing = try transition(id, .dialed)
        makeWay(for: id)
        let system = system
        let started: Result<Void, CallError> = await systemRequests.run { @MainActor in
            do throws(CallError) {
                try await system.requestStart(ringing)
                return .success(())
            } catch {
                return .failure(error)
            }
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
        request("mute") { system throws(CallError) in try await system.requestMute(isMuted, for: id) }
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
    /// - Throws: ``CallError/busy`` when the policy turns the call away: tell the caller. ``CallError/callEnded``
    ///   for a late copy of a call that ended. When the system won't ring it, why, such as
    ///   ``CallError/filteredByFocus``; the call then ends as ``CallEndReason/silenced`` or
    ///   ``CallEndReason/failed``.
    public func reportIncomingCall(_ incoming: IncomingCall) async throws(CallError) -> Call {
        if let call = records[incoming.id]?.call {
            return call
        }
        guard !hasEnded(incoming.id) else { throw .callEnded }
        guard !isBusy else {
            log.notice("Call \(redacted: incoming.id) turned away: busy in another")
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

    /// The other side answered this device's call, which now connects.
    public func reportAnswered(_ id: UUID) {
        guard (try? transition(id, .remoteAnswered)) != nil else { return }
        let system = system
        systemRequests.enqueue { @MainActor in system.reportConnecting(id) }
    }

    /// The call's media is through: the call is connected, or, on hold, will be when it's resumed.
    ///
    /// The first time, the call's ``Call/connectedDate`` is set and the system's call timer starts.
    public func reportConnected(_ id: UUID) {
        let date = now()
        var isFirst = false
        let changed = try? transition(id, .connected) { call in
            if call.connectedDate == nil {
                call.connectedDate = date
                isFirst = true
            }
        }
        guard changed != nil, isFirst else { return }
        let system = system
        systemRequests.enqueue { @MainActor in system.reportConnected(id, at: date) }
    }

    /// The call's media dropped: the call reconnects, with the policy's reconnect time to get its connection
    /// back.
    public func reportConnectionLost(_ id: UUID) {
        _ = try? transition(id, .connectionLost)
    }

    /// The call ended elsewhere: the other side hung up, declined or was busy, or the signalling failed.
    public func reportEnded(_ id: UUID, reason: CallEndReason) {
        end(id, reason: reason, system: .report)
    }

    // MARK: Pushes

    /// Rings a call a VoIP push brought, reporting it to the system before this returns, as iOS requires.
    ///
    /// Every push reports a call: a copy of the push for a call that's here is reported again, which the system
    /// takes as shown already; one for a call that ended is reported and ended at once; one that comes during
    /// another call when the policy doesn't allow a second is reported, then ended as busy.
    func receivePushedCall(_ incoming: IncomingCall, completion: @escaping @MainActor () -> Void) {
        if let call = records[incoming.id]?.call {
            log.info("A push for call \(redacted: incoming.id), which is here already")
            system.reportIncomingCall(call) { _ in completion() }
            return
        }
        if hasEnded(incoming.id) {
            log.info("A push for call \(redacted: incoming.id), which ended: reported and ended")
            system.reportDiscardedCall(completion: completion)
            return
        }
        // What the center asks of the system about this call waits until the system has it.
        let reported = Gate()
        systemRequests.enqueue { await reported.wait() }
        if isBusy {
            let call = Call(incoming, state: .incomingRinging)
            system.reportIncomingCall(call) { _ in
                reported.open()
                completion()
            }
            turnAway(incoming)
            return
        }
        let ringing = admit(incoming)
        system.reportIncomingCall(ringing) { [weak self] result in
            reported.open()
            if case .failure(let error) = result {
                self?.systemDidNotShow(incoming.id, error)
            }
            completion()
        }
    }

    // MARK: What the system does

    /// Does what the system's call screen performs, and says whether it was done.
    func perform(_ action: CallSystemAction) -> Bool {
        log.debug("The system performs \(public: action.logName)")
        switch action {
        case .start(let id):
            return records[id]?.call.direction == .outgoing
        case .answer(let id):
            guard let call = records[id]?.call, call.direction == .incoming else { return false }
            guard call.state == .incomingRinging else {
                // Answered in the app already: this is the system following.
                return true
            }
            return (try? answerCall(id, requestingSystem: false)) != nil
        case .end(let id):
            if let call = records[id]?.call {
                end(id, reason: Self.localEndReason(for: call), system: .none)
            }
            // A call the center ended already: the system follows.
            return true
        case .setHeld(let id, let isOnHold):
            guard let call = records[id]?.call else { return false }
            guard (call.state == .held) != isOnHold else { return true }
            return isOnHold
                ? (try? hold(id, requestingSystem: false)) != nil
                : (try? resume(id, requestingSystem: false)) != nil
        case .setMuted(let id, let isMuted):
            guard records[id] != nil else { return false }
            mute(id, isMuted)
            return true
        case .activateAudio:
            let media = media
            mediaCommands.enqueue { await media.startAudio() }
            return true
        case .deactivateAudio:
            let media = media
            mediaCommands.enqueue { await media.stopAudio() }
            return true
        case .reset:
            log.warning("The system's call service reset: every call ends")
            for id in records.keys {
                end(id, reason: .failed, system: .none)
            }
            return true
        }
    }

    // MARK: Moving calls on

    /// Moves a call on by `event`, after `change` updates it, and arms the time limit of the state it reaches.
    ///
    /// - Returns: The call as it is now.
    @discardableResult
    private func transition(
        _ id: UUID,
        _ event: CallEvent,
        updating change: (inout Call) -> Void = { _ in }
    ) throws(CallError) -> Call {
        guard var record = records[id] else {
            log.debug("Call \(redacted: id) isn't live: \(public: event.logName) ignored")
            throw missingCallError(id)
        }
        let before = record.machine.state
        do throws(CallError) {
            try record.machine.apply(event)
        } catch {
            log.debug("Call \(redacted: id) is \(public: before.logName): \(public: event.logName) ignored")
            throw error
        }
        let after = record.machine.state
        record.call.state = after
        change(&record.call)
        if after != before {
            record.timeout?.task.cancel()
            record.timeout = armTimeout(for: after, of: id)
            log.info("Call \(redacted: id): \(public: before.logName) to \(public: after.logName)")
        }
        if after.isLive {
            records[id] = record
        } else {
            record.call.endedDate = now()
            records[id] = nil
            remember(record.call)
        }
        publish(record.call)
        return record.call
    }

    /// Ends a call for `reason`, telling the system as `notice` says, and stops its media.
    private func end(_ id: UUID, reason: CallEndReason, system notice: SystemNotice) {
        let wasMediaStarted = records[id]?.isMediaStarted ?? false
        guard let call = try? transition(id, .ended(reason)), let date = call.endedDate else { return }
        let system = system
        switch notice {
        case .request:
            request("end") { system throws(CallError) in try await system.requestEnd(id) }
        case .report:
            systemRequests.enqueue { @MainActor in system.reportEnded(id, reason: reason, at: date) }
        case .none:
            break
        }
        if wasMediaStarted {
            let media = media
            mediaCommands.enqueue { await media.stop(call) }
        }
    }

    private func answerCall(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        try transition(id, .answered)
        makeWay(for: id)
        if requestingSystem {
            request("answer") { system throws(CallError) in try await system.requestAnswer(id) }
        }
        startMedia(id)
    }

    private func hold(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .held)
        setMediaHeld(true, call)
        if requestingSystem {
            request("hold") { system throws(CallError) in try await system.requestHold(true, for: id) }
        }
    }

    private func resume(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .resumed)
        makeWay(for: id)
        setMediaHeld(false, call)
        if requestingSystem {
            request("resume") { system throws(CallError) in try await system.requestHold(false, for: id) }
        }
    }

    /// Sets whether a call is muted; returns whether that changed anything.
    @discardableResult
    private func mute(_ id: UUID, _ isMuted: Bool) -> Bool {
        guard var record = records[id], record.call.isMuted != isMuted else { return false }
        record.call.isMuted = isMuted
        records[id] = record
        publish(record.call)
        if record.isMediaStarted {
            let media = media
            let call = record.call
            mediaCommands.enqueue { await media.setMuted(isMuted, for: call) }
        }
        return true
    }

    /// Changes what the system's screen shows of a call.
    private func update(_ id: UUID, _ change: (inout Call) -> Void) throws(CallError) {
        guard var record = records[id] else { throw missingCallError(id) }
        let before = record.call
        change(&record.call)
        guard record.call != before else { return }
        records[id] = record
        publish(record.call)
        let system = system
        let call = record.call
        systemRequests.enqueue { @MainActor in system.reportUpdated(call) }
    }

    // MARK: Several calls

    /// Whether the policy turns a new call away now.
    private var isBusy: Bool {
        guard !records.isEmpty else { return false }
        switch policy.callWaiting {
        case .off:
            return true
        case .holdActiveCall, .endActiveCall:
            return records.count >= 2 || records.values.contains { $0.call.state.isRinging }
        }
    }

    /// Puts every other call on hold, or ends it, as the policy's call waiting says, so `id` is the active call.
    private func makeWay(for id: UUID) {
        let others = records.values.map(\.call).filter { $0.id != id }
        for other in others {
            switch policy.callWaiting {
            case .holdActiveCall:
                guard other.state != .held else { continue }
                do throws(CallError) {
                    try hold(other.id, requestingSystem: true)
                } catch {
                    // A call that can't be held yet, still ringing, ends instead.
                    end(other.id, reason: Self.localEndReason(for: other), system: .request)
                }
            case .off, .endActiveCall:
                end(other.id, reason: Self.localEndReason(for: other), system: .request)
            }
        }
    }

    /// Keeps a call that came in, ringing.
    private func admit(_ incoming: IncomingCall) -> Call {
        records[incoming.id] = Record(call: Call(incoming, state: .idle))
        // A call that isn't live is admitted idle, which always takes `received`.
        return (try? transition(incoming.id, .received)) ?? Call(incoming, state: .incomingRinging)
    }

    /// Turns away a call that came in during another, as busy: it's reported ended, and comes through
    /// ``updates()`` once so the app can tell the caller.
    private func turnAway(_ incoming: IncomingCall) {
        let date = now()
        var call = Call(incoming, state: .ended(.busy))
        call.endedDate = date
        remember(call)
        publish(call)
        log.notice("Call \(redacted: incoming.id) turned away: busy in another")
        let system = system
        systemRequests.enqueue { @MainActor in system.reportEnded(incoming.id, reason: .busy, at: date) }
    }

    /// The system won't ring a call that came in: it ends, and the system isn't told, as it never had it.
    private func systemDidNotShow(_ id: UUID, _ error: CallError) {
        log.notice("The system didn't ring call \(redacted: id): \(error)")
        end(id, reason: error.endReasonForUnshownCall, system: .none)
    }

    /// How a call ends when the person on this device ends it: declined while it rings here, hung up otherwise.
    private static func localEndReason(for call: Call) -> CallEndReason {
        call.state == .incomingRinging ? .declined : .hungUp
    }

    // MARK: Time limits

    /// Arms the time limit of `state`, or none for a state without one.
    private func armTimeout(for state: CallState, of id: UUID) -> Timeout? {
        let limit: Duration
        let reason: CallEndReason
        switch state {
        case .outgoingRinging:
            (limit, reason) = (policy.outgoingRingTimeout, .unanswered)
        case .incomingRinging:
            (limit, reason) = (policy.incomingRingTimeout, .unanswered)
        case .connecting:
            (limit, reason) = (policy.connectTimeout, .couldNotConnect)
        case .reconnecting:
            (limit, reason) = (policy.reconnectTimeout, .connectionLost)
        case .idle, .connected, .held, .ended:
            return nil
        }
        lastTimeoutID &+= 1
        let timeoutID = lastTimeoutID
        let deadline = timeline.now + limit
        let timeline = timeline
        let task = Task { [weak self] in
            do {
                try await timeline.sleep(until: deadline)
            } catch {
                return
            }
            self?.timeoutRanOut(timeoutID, of: id, reason: reason)
        }
        return Timeout(id: timeoutID, deadline: deadline, task: task)
    }

    private func timeoutRanOut(_ timeoutID: UInt64, of id: UUID, reason: CallEndReason) {
        // A timeout replaced since, by the call moving on, has nothing to end.
        guard records[id]?.timeout?.id == timeoutID else { return }
        log.notice("Call \(redacted: id) ran out of time: \(public: reason.logName)")
        end(id, reason: reason, system: .report)
    }

    /// When the time limit armed for a call runs out, as a time since the center started; nil when none is armed.
    func timeoutDeadline(for id: UUID) -> Duration? {
        records[id]?.timeout?.deadline
    }

    // MARK: Media

    private func startMedia(_ id: UUID) {
        guard var record = records[id], !record.isMediaStarted else { return }
        record.isMediaStarted = true
        records[id] = record
        let media = media
        let call = record.call
        mediaCommands.enqueue { [weak self] in
            do {
                try await media.start(call)
            } catch {
                await self?.mediaDidFail(id, error)
            }
        }
    }

    private func mediaDidFail(_ id: UUID, _ error: any Error) {
        log.error("The media of call \(redacted: id) didn't start: \(error)")
        end(id, reason: .failed, system: .report)
    }

    private func setMediaHeld(_ isOnHold: Bool, _ call: Call) {
        guard records[call.id]?.isMediaStarted == true else { return }
        let media = media
        mediaCommands.enqueue { await media.setHeld(isOnHold, for: call) }
    }

    // MARK: Bookkeeping

    /// Asks the system for `what`, after what's asked already; a refusal is logged.
    private func request(
        _ what: String,
        _ job: @escaping @MainActor @Sendable (any CallSystem) async throws(CallError) -> Void
    ) {
        let system = system
        let log = log
        systemRequests.enqueue { @MainActor in
            do throws(CallError) {
                try await job(system)
            } catch {
                log.warning("The system refused to \(public: what): \(error)")
            }
        }
    }

    private func publish(_ call: Call) {
        if let index = calls.firstIndex(where: { $0.id == call.id }) {
            if call.state.isLive {
                calls[index] = call
            } else {
                calls.remove(at: index)
            }
        } else if call.state.isLive {
            calls.append(call)
        }
        for continuation in subscribers.values {
            continuation.yield(call)
        }
    }

    private func remember(_ call: Call) {
        endedCalls.append(call)
        if endedCalls.count > Self.endedCallMemory {
            endedCalls.removeFirst()
        }
    }

    private func hasEnded(_ id: UUID) -> Bool {
        endedCalls.contains { $0.id == id }
    }

    /// The call as it is now, live or lately ended.
    private func latest(_ id: UUID) -> Call? {
        records[id]?.call ?? endedCalls.last { $0.id == id }
    }

    private func missingCallError(_ id: UUID) -> CallError {
        hasEnded(id) ? .callEnded : .callNotFound
    }

    /// Waits until what the center has asked of the system and the media engine so far is done, for tests.
    func waitUntilIdle() async {
        for _ in 0..<2 {
            await systemRequests.waitUntilIdle()
            await mediaCommands.waitUntilIdle()
        }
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
