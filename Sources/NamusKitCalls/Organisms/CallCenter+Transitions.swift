import Foundation
import NamusKitCore

extension CallCenter {
    // MARK: Moving calls on

    /// Moves a call on by `event`, arms the time limit of the state it reaches, and tells the system the call is
    /// connecting or, the first time it's through, connected.
    ///
    /// - Returns: The call as it is now.
    @discardableResult
    func transition(_ id: UUID, _ event: CallEvent) throws(CallError) -> Call {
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
        let system = system
        if event == .remoteAnswered {
            systemRequests.enqueue { @MainActor in system.reportConnecting(id) }
        }
        if record.call.connectedDate == nil, Self.isFirstConnection(event, reaching: after) {
            let date = now()
            record.call.connectedDate = date
            systemRequests.enqueue { @MainActor in system.reportConnected(id, at: date) }
        }
        if after != before {
            record.timeout?.task.cancel()
            record.timeout = armTimeout(for: after, of: id)
            log.debug("""
                Call \(redacted: id): \(public: before.logName) to \(public: after.logName) on \
                \(public: event.logName)
                """)
        } else {
            log.debug("Call \(redacted: id) stays \(public: after.logName) on \(public: event.logName)")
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

    /// Whether `event`, reaching `state`, puts the call's media through for the first time it could be: as it
    /// connects, as it's answered with its media through already, or as its media comes through while it's held.
    /// Media that comes through while the call still rings waits for the answer.
    static func isFirstConnection(_ event: CallEvent, reaching state: CallState) -> Bool {
        state == .connected || (state == .held && event == .connected)
    }

    /// Ends a call for `reason`, telling the system as `notice` says, and stops its media: started, or prepared as it
    /// rang here.
    func end(_ id: UUID, reason: CallEndReason, system notice: SystemNotice) {
        let mediaStage = records[id]?.media ?? .none
        guard let call = try? transition(id, .ended(reason)), let date = call.endedDate else { return }
        log.info("Call \(redacted: id) ended: \(public: reason.logName)")
        let system = system
        switch notice {
        case .request:
            request(.end(id))
        case .report:
            systemRequests.enqueue { @MainActor in system.reportEnded(id, reason: reason, at: date) }
        case .none:
            break
        }
        if mediaStage != .none {
            log.debug("Stopping the media of call \(redacted: id)")
            let media = media
            mediaCommands.enqueue { await media.stop(call) }
        }
    }

    /// Answers a call ringing here. The answer goes to the system before the other calls make way, so the system
    /// keeps the audio on between them, as it does for its own "End & Accept".
    func answerCall(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        try transition(id, .answered)
        if requestingSystem {
            request(.answer(id))
        }
        makeWay(for: id)
        startMedia(id)
    }

    func hold(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .held)
        setMediaHeld(true, call)
        if requestingSystem {
            request(.setHeld(id, isOnHold: true))
        }
    }

    func resume(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .resumed)
        makeWay(for: id)
        setMediaHeld(false, call)
        if requestingSystem {
            request(.setHeld(id, isOnHold: false))
        }
    }

    /// Sets whether a call is muted; returns whether that changed anything.
    @discardableResult
    func mute(_ id: UUID, _ isMuted: Bool) -> Bool {
        guard var record = records[id] else { return false }
        guard record.call.isMuted != isMuted else {
            log.debug("Call \(redacted: id) is \(public: isMuted ? "muted" : "unmuted") already")
            return false
        }
        record.call.isMuted = isMuted
        records[id] = record
        publish(record.call)
        log.debug("Call \(redacted: id) muted: \(isMuted)")
        if record.media == .started {
            let media = media
            let call = record.call
            mediaCommands.enqueue { await media.setMuted(isMuted, for: call) }
        }
        return true
    }

    /// Changes what the system's screen shows of a call; returns whether that changed anything.
    @discardableResult
    func update(_ id: UUID, _ change: (inout Call) -> Void) throws(CallError) -> Bool {
        guard var record = records[id] else { throw missingCallError(id) }
        let before = record.call
        change(&record.call)
        guard record.call != before else {
            log.debug("Call \(redacted: id) shows that already: nothing changed")
            return false
        }
        records[id] = record
        publish(record.call)
        let system = system
        let call = record.call
        systemRequests.enqueue { @MainActor in system.reportUpdated(call) }
        return true
    }

    // MARK: Several calls

    /// Whether the policy turns a new call away now.
    var isBusy: Bool {
        guard !records.isEmpty else { return false }
        switch policy.callWaiting {
        case .off:
            return true
        case .holdActiveCall, .endActiveCall:
            return records.count >= 2 || records.values.contains { $0.call.state.isRinging }
        }
    }

    /// Puts every other call on hold, or ends it, as the policy's call waiting says, so `id` is the active call. A
    /// call ringing here isn't in the way: it rings on until the person answers or declines it.
    func makeWay(for id: UUID) {
        let others = records.values.map(\.call).filter { $0.id != id && $0.state != .incomingRinging }
        for other in others {
            switch policy.callWaiting {
            case .holdActiveCall:
                guard other.state != .held else { continue }
                do throws(CallError) {
                    try hold(other.id, requestingSystem: true)
                    log.info("Put call \(redacted: other.id) on hold for call \(redacted: id)")
                } catch {
                    // A call that can't be held yet, still ringing, ends instead.
                    log.notice("Call \(redacted: other.id) can't be held yet: ended for call \(redacted: id)")
                    end(other.id, reason: Self.localEndReason(for: other), system: .request)
                }
            case .off, .endActiveCall:
                log.info("Ending call \(redacted: other.id) for call \(redacted: id)")
                end(other.id, reason: Self.localEndReason(for: other), system: .request)
            }
        }
    }

    /// Keeps a call that came in, ringing, and has the media engine get its media ready.
    func admit(_ incoming: IncomingCall) -> Call {
        records[incoming.id] = Record(call: Call(incoming, state: .idle))
        // A call that isn't live is admitted idle, which always takes `received`.
        let ringing = (try? transition(incoming.id, .received)) ?? Call(incoming, state: .incomingRinging)
        prepareMedia(ringing)
        return ringing
    }

    /// Turns away a call that came in during another, as busy: it's remembered, so a later copy of it is turned
    /// away too, and comes through ``updates()`` once so the app can tell the caller. A call a push brought is
    /// reported ended to the system, which has it; one the app's signalling brought never reached the system.
    func turnAway(_ incoming: IncomingCall, reportingToSystem: Bool) {
        let date = now()
        var call = Call(incoming, state: .ended(.busy))
        call.endedDate = date
        remember(call)
        publish(call)
        log.notice("Call \(redacted: incoming.id) turned away: busy in another")
        guard reportingToSystem else { return }
        log.debug("Telling the system call \(redacted: incoming.id) ended as busy")
        let system = system
        systemRequests.enqueue { @MainActor in system.reportEnded(incoming.id, reason: .busy, at: date) }
    }

    /// The system won't ring a call that came in: it ends, and the system isn't told, as it never had it.
    func systemDidNotShow(_ id: UUID, _ error: CallError) {
        let reason = error.endReasonForUnshownCall
        // A call silenced by a Focus is a branch taken, which the end logs as its outcome; any other is a failure.
        log.write("The system didn't ring call \(redacted: id): \(error)", at: reason == .silenced ? .debug : .error)
        end(id, reason: reason, system: .none)
    }

    /// How a call ends when the person on this device ends it: declined while it rings here, hung up otherwise.
    static func localEndReason(for call: Call) -> CallEndReason {
        call.state == .incomingRinging ? .declined : .hungUp
    }

    // MARK: Time limits

    /// Arms the time limit of `state`, or none for a state without one.
    func armTimeout(for state: CallState, of id: UUID) -> Timeout? {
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
        let deadline = stopwatch.elapsed + limit
        log.debug("Call \(redacted: id) has \(limit) while \(public: state.logName)")
        let stopwatch = stopwatch
        let task = Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self?.timeoutRanOut(timeoutID, of: id, reason: reason)
        }
        return Timeout(id: timeoutID, deadline: deadline, task: task)
    }

    func timeoutRanOut(_ timeoutID: UInt64, of id: UUID, reason: CallEndReason) {
        // A timeout replaced since, by the call moving on, has nothing to end.
        guard records[id]?.timeout?.id == timeoutID else {
            log.debug("A time limit of call \(redacted: id) ran out after it was replaced: ignored")
            return
        }
        // Nobody answering is how a call often ends, a branch taken, which the end logs as its outcome; a call that
        // can't connect, or get its connection back, failed.
        let level: LogLevel = reason == .unanswered ? .debug : .error
        log.write("Call \(redacted: id) ran out of time: \(public: reason.logName)", at: level)
        end(id, reason: reason, system: .report)
    }

    /// When the time limit armed for a call runs out, as a time since the center started; nil when none is armed.
    func timeoutDeadline(for id: UUID) -> Duration? {
        records[id]?.timeout?.deadline
    }

    // MARK: Media

    /// Has the media engine get a call ringing here ready for what comes before it's answered.
    func prepareMedia(_ call: Call) {
        guard var record = records[call.id], record.media == .none else { return }
        record.media = .prepared
        records[call.id] = record
        log.debug("Preparing the media of call \(redacted: call.id)")
        let media = media
        mediaCommands.enqueue { await media.prepare(call) }
    }

    func startMedia(_ id: UUID) {
        guard var record = records[id], record.media != .started else { return }
        record.media = .started
        records[id] = record
        log.debug("Starting the media of call \(redacted: id)")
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

    func mediaDidFail(_ id: UUID, _ error: any Error) {
        log.error("The media of call \(redacted: id) didn't start: \(error)")
        end(id, reason: .failed, system: .report)
    }

    func setMediaHeld(_ isOnHold: Bool, _ call: Call) {
        guard records[call.id]?.media == .started else { return }
        log.debug("The media of call \(redacted: call.id) held: \(isOnHold)")
        let media = media
        mediaCommands.enqueue { await media.setHeld(isOnHold, for: call) }
    }

    // MARK: Bookkeeping

    /// Asks the system for `request` after what's asked and reported already, without waiting for it to be done:
    /// `completion` hears how it went, and logs a refusal as it decides what follows; with no `completion`, the
    /// refusal is logged here.
    func request(
        _ request: CallSystemRequest,
        completion: (@MainActor @Sendable (Result<Void, CallError>) -> Void)? = nil
    ) {
        let system = system
        let log = log
        let refusalLevel: LogLevel = completion == nil ? .warning : .debug
        log.debug("Asking the system to \(public: request.logName) call \(redacted: request.callID)")
        systemRequests.enqueue { @MainActor in
            system.request(request) { result in
                switch result {
                case .success:
                    log.debug("The system did \(public: request.logName) call \(redacted: request.callID)")
                case .failure(let error):
                    log.write("""
                        The system refused to \(public: request.logName) call \(redacted: request.callID): \(error)
                        """, at: refusalLevel)
                }
                completion?(result)
            }
        }
    }

    func publish(_ call: Call) {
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

    func remember(_ call: Call) {
        endedCalls.append(call)
        if endedCalls.count > Self.endedCallMemory {
            endedCalls.removeFirst()
        }
    }

    func hasEnded(_ id: UUID) -> Bool {
        endedCalls.contains { $0.id == id }
    }

    /// The call as it is now, live or lately ended.
    func latest(_ id: UUID) -> Call? {
        records[id]?.call ?? endedCalls.last { $0.id == id }
    }

    func missingCallError(_ id: UUID) -> CallError {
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
