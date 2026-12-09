import Foundation
import NamusKitCore

// How a share starts and ends: the start's result, tearing down, the ends it can come to, and its state.
extension LocationShare {
    /// Ends a share that's sharing, and hands its end to the sender after every update before it.
    func end(_ reason: EndReason) {
        guard state == .sharing else { return }
        close(reason)
    }

    /// Ends the share, and returns once its end has gone.
    func finish(_ reason: EndReason) async {
        close(reason)
        await waitForEnd()
    }

    /// Stops everything, and queues the end: updates still waiting are dropped, and a location on its way is
    /// cancelled, so the end goes next.
    func close(_ reason: EndReason) {
        tearDown()
        setState(.ended(reason))
        dropUpdatesBeforeTheEnd()
        log.info("Ended the share: \(public: reason.rawValue); the end is update \(nextSequence)")
        enqueue(.ended(reason), kind: "end", role: .end)
    }

    /// When the source's stream for the start `attempt` has ended.
    func sourceEnded(attempt: Int) {
        guard attempt == self.attempt else { return }
        switch state {
        case .starting:
            log.warning("The system stopped giving locations before the share started")
            failStart(.locationUnavailable, endingAs: .locationUnavailable)
        case .sharing:
            log.warning("The system stopped giving locations")
            end(.locationUnavailable)
        case .ready, .ended:
            break
        }
    }

    func firstLocationTimedOut(attempt: Int) {
        guard attempt == self.attempt, state == .starting, !isSendingFirst else { return }
        log.error("Couldn't start the share: no recent location within \(policy.firstLocationTimeout)")
        failStart(.locationUnavailable, endingAs: .locationUnavailable)
    }

    /// When the end date of the start `attempt` has come: the share ends, and if it hadn't started yet, its start
    /// returns once the end has gone, as when the end date had passed before it started.
    func expire(attempt: Int) async {
        guard attempt == self.attempt else { return }
        switch state {
        case .starting:
            log.notice("The share's end date came before it started: sending only its end")
            close(.expired)
            await waitForEnd()
            finishStart(.success(()))
        case .sharing:
            close(.expired)
        case .ready, .ended:
            break
        }
    }

    /// When the task starting the attempt `attempt` is cancelled. A first update already on its way is let finish.
    func cancelStart(attempt: Int) {
        guard attempt == self.attempt, state == .starting, !isSendingFirst else { return }
        log.info("The start was cancelled")
        failStart(.cancelled, endingAs: .stopped)
    }

    /// Tells a share's start why it failed. Before the first update goes, the share is ready to start again; once
    /// it's on its way, the other side has the share, so the share ends, as `reason` says, with an end after it.
    func failStart(_ error: PlacesError, endingAs reason: EndReason) {
        guard state == .starting else { return }
        if isSendingFirst {
            log.notice("The share's start failed with its first update on its way: ending it")
            close(reason)
        } else {
            tearDown()
            lastSent = nil
            latest = nil
            setState(.ready)
        }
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

    func setState(_ newState: State) {
        guard newState != state else { return }
        broadcast.publish(newState)
        log.debug("The share is \(public: newState.logName)")
        if case .ended = newState {
            broadcast.finish()
        }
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
