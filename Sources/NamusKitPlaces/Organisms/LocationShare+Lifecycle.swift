import Foundation
import NamusKitCore

// How a share starts and ends: the start's result, tearing down, the chain of sends and the state.
extension LocationShare {
    /// Ends a share that's sharing.
    func end(_ reason: EndReason) async {
        guard state == .sharing else { return }
        await finish(reason)
    }

    /// Stops everything, and sends the end.
    func finish(_ reason: EndReason) async {
        tearDown()
        setState(.ended(reason))
        log.info("Ended the share: \(public: reason.rawValue); the end is update \(nextSequence)")
        _ = await send(.ended(reason), kind: "end", failureLevel: .error).value
    }

    func sourceEnded() async {
        switch state {
        case .starting:
            log.warning("The system stopped giving locations before the share started")
            failStart(.locationUnavailable)
        case .sharing:
            log.warning("The system stopped giving locations")
            await end(.locationUnavailable)
        case .ready, .ended:
            break
        }
    }

    func firstLocationTimedOut() {
        guard state == .starting, !isSendingFirst else { return }
        log.error("Couldn't start the share: no recent location within \(policy.firstLocationTimeout)")
        failStart(.locationUnavailable)
    }

    func cancelStart() {
        guard state == .starting else { return }
        log.info("The start was cancelled")
        failStart(.cancelled)
    }

    /// Puts a share that's starting back to ready, and tells its start why.
    func failStart(_ error: PlacesError) {
        guard state == .starting else { return }
        tearDown()
        setState(.ready)
        finishStart(.failure(error))
    }

    func tearDown() {
        for task in [watching, firstLocationTimer, expiry, updateTimer] {
            task?.cancel()
        }
        watching = nil
        firstLocationTimer = nil
        expiry = nil
        updateTimer = nil
        pending = nil
    }

    func waitForStart() async -> Result<Void, PlacesError> {
        if let startResult {
            return startResult
        }
        return await withCheckedContinuation { continuation in
            startWaiter = continuation
        }
    }

    func finishStart(_ result: Result<Void, PlacesError>) {
        if let startWaiter {
            self.startWaiter = nil
            startResult = nil
            startWaiter.resume(returning: result)
        } else {
            startResult = result
        }
    }

    /// Hands an update to the sender once the one before it has gone, and says whether it went.
    func send(
        _ content: Content,
        kind: StaticString,
        failureLevel: LogLevel = .warning
    ) -> Task<Bool, Never> {
        guard let endDate else { return Task { false } }
        let update = Update(sequence: nextSequence, content: content, endDate: endDate, date: now())
        nextSequence += 1
        let previous = lastSend
        let task = Task { [sender, log] in
            _ = await previous?.value
            do {
                try await sender.send(update)
                log.debug("Sent update \(update.sequence): \(public: kind)")
                return true
            } catch {
                log.write("Couldn't send update \(update.sequence), the \(public: kind): \(error)", at: failureLevel)
                return false
            }
        }
        lastSend = task
        return task
    }

    func setState(_ newState: State) {
        guard newState != state else { return }
        state = newState
        log.debug("The share is \(public: newState.logName)")
        for watcher in stateWatchers.values {
            watcher.yield(newState)
        }
        if case .ended = newState {
            let watchers = stateWatchers.values
            stateWatchers = [:]
            for watcher in watchers {
                watcher.finish()
            }
        }
    }

    func removeStateWatcher(_ id: UInt64) {
        stateWatchers[id] = nil
    }

    func remaining(until endDate: Date) -> Duration {
        .seconds(max(0, endDate.timeIntervalSince(now())))
    }
}

extension LocationShare.State {
    /// The state's name for logs: "ready", "starting", "sharing" or "ended".
    var logName: String {
        switch self {
        case .ready: "ready"
        case .starting: "starting"
        case .sharing: "sharing"
        case .ended(let reason): "ended (\(reason.rawValue))"
        }
    }
}
