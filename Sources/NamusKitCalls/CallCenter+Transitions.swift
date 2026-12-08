import Foundation
import NamusKitCore

extension CallCenter {
    // MARK: Moving calls on

    /// Moves a call on by `event`, after `change` updates it, and arms the time limit of the state it reaches.
    ///
    /// - Returns: The call as it is now.
    @discardableResult
    func transition(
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
    func end(_ id: UUID, reason: CallEndReason, system notice: SystemNotice) {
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

    func answerCall(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        try transition(id, .answered)
        makeWay(for: id)
        if requestingSystem {
            request("answer") { system throws(CallError) in try await system.requestAnswer(id) }
        }
        startMedia(id)
    }

    func hold(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .held)
        setMediaHeld(true, call)
        if requestingSystem {
            request("hold") { system throws(CallError) in try await system.requestHold(true, for: id) }
        }
    }

    func resume(_ id: UUID, requestingSystem: Bool) throws(CallError) {
        let call = try transition(id, .resumed)
        makeWay(for: id)
        setMediaHeld(false, call)
        if requestingSystem {
            request("resume") { system throws(CallError) in try await system.requestHold(false, for: id) }
        }
    }

    /// Sets whether a call is muted; returns whether that changed anything.
    @discardableResult
    func mute(_ id: UUID, _ isMuted: Bool) -> Bool {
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
    func update(_ id: UUID, _ change: (inout Call) -> Void) throws(CallError) {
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
    var isBusy: Bool {
        guard !records.isEmpty else { return false }
        switch policy.callWaiting {
        case .off:
            return true
        case .holdActiveCall, .endActiveCall:
            return records.count >= 2 || records.values.contains { $0.call.state.isRinging }
        }
    }

    /// Puts every other call on hold, or ends it, as the policy's call waiting says, so `id` is the active call.
    func makeWay(for id: UUID) {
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
    func admit(_ incoming: IncomingCall) -> Call {
        records[incoming.id] = Record(call: Call(incoming, state: .idle))
        // A call that isn't live is admitted idle, which always takes `received`.
        return (try? transition(incoming.id, .received)) ?? Call(incoming, state: .incomingRinging)
    }

    /// Turns away a call that came in during another, as busy: it's reported ended, and comes through
    /// ``updates()`` once so the app can tell the caller.
    func turnAway(_ incoming: IncomingCall) {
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
    func systemDidNotShow(_ id: UUID, _ error: CallError) {
        log.notice("The system didn't ring call \(redacted: id): \(error)")
        end(id, reason: error.endReasonForUnshownCall, system: .none)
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

    func timeoutRanOut(_ timeoutID: UInt64, of id: UUID, reason: CallEndReason) {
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

    func startMedia(_ id: UUID) {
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

    func mediaDidFail(_ id: UUID, _ error: any Error) {
        log.error("The media of call \(redacted: id) didn't start: \(error)")
        end(id, reason: .failed, system: .report)
    }

    func setMediaHeld(_ isOnHold: Bool, _ call: Call) {
        guard records[call.id]?.isMediaStarted == true else { return }
        let media = media
        mediaCommands.enqueue { await media.setHeld(isOnHold, for: call) }
    }

    // MARK: Bookkeeping

    /// Asks the system for `what`, after what's asked already; a refusal is logged.
    func request(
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
