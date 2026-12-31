import Foundation
import NamusKitCore

// Following the location while a share starts and while it's on: what each update does, and the timers that send a
// held move, a heartbeat and the end. Nothing here waits for the sender: updates go through the queue in
// LocationShare+Sending.swift, so the share takes the next location, a change of permission or the end of the
// system's locations while an update is on its way.
extension LocationShare {
    /// What the person allows, asking for while-in-use access when the app hasn't asked yet.
    func authorizationToStart() async -> LocationAuthorization {
        let authorization = await source.authorization
        guard authorization.access == .notDetermined else { return authorization }
        log.info("Asking for location permission whileInUse")
        let answer = await source.requestAuthorization(.whileInUse)
        log.notice("Location permission after asking: \(public: answer.logName)")
        return answer
    }

    /// Follows the source's updates for the start `attempt`, gives the first location its time limit, and arms the
    /// end.
    func startFollowing(attempt: Int) {
        startResult = nil
        let updates = source.locationUpdates()
        watching = Task {
            for await update in updates {
                self.receive(update, attempt: attempt)
            }
            self.sourceEnded(attempt: attempt)
        }
        let now = stopwatch.elapsed
        firstLocationTimer = timer(
            until: now + policy.firstLocationTimeout,
            firing: .firstLocationTimeout(attempt: attempt)
        )
        if let endDate {
            expiry = timer(until: now + remaining(until: endDate), firing: .expiry(attempt: attempt))
        }
    }

    /// Takes what the source reported for the start `attempt`; a report for an earlier start is stale.
    func receive(_ update: LocationUpdate, attempt: Int) {
        guard attempt == self.attempt else { return }
        switch update {
        case .authorizationChanged(let authorization):
            authorizationChanged(to: authorization)
        case .unavailable:
            log.debug("The location is unavailable for now")
        case .location(let location):
            guard policy.isFresh(location, now: now()) else {
                log.debug("Left out a location older than the maximum age")
                return
            }
            switch state {
            case .starting: sendFirst(location)
            case .sharing: consider(location)
            case .ready, .ended: break
            }
        }
    }

    /// Ends the share, or its start, when the person stops letting the app have their location.
    func authorizationChanged(to authorization: LocationAuthorization) {
        log.notice("Location permission changed to \(public: authorization.logName)")
        guard !authorization.allowsUpdates else { return }
        switch state {
        case .starting: failStart(.notAuthorized(authorization.access), endingAs: .authorizationRevoked)
        case .sharing: end(.authorizationRevoked)
        case .ready, .ended: break
        }
    }

    /// Hands the first location to the sender, or, while the first is on its way, holds the latest for after it.
    func sendFirst(_ location: Location) {
        guard !isSendingFirst else {
            pending = location
            log.debug("Holding a location until the first update has gone")
            return
        }
        isSendingFirst = true
        let shared = precision.coarsen(location, after: nil)
        latest = location
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        enqueue(.location(shared), kind: "first", role: .first(attempt: attempt))
    }

    /// When the sender has returned from the first update of the start `attempt`: the share is on if it went.
    func firstUpdateWent(_ sent: Bool, attempt: Int) {
        guard attempt == self.attempt else { return }
        isSendingFirst = false
        guard state == .starting else { return }
        guard sent else {
            failStart(.sendFailed, endingAs: .stopped)
            return
        }
        firstLocationTimer?.cancel()
        firstLocationTimer = nil
        setState(.sharing)
        scheduleUpdateTimer()
        finishStart(.success(()))
        if let next = pending {
            pending = nil
            consider(next)
        }
    }

    /// Sends `location` if it moved far enough and the minimum interval has passed, holds it if it came too soon, and
    /// leaves it out if it didn't move.
    func consider(_ location: Location) {
        guard state == .sharing, let lastSent else { return }
        latest = location
        let candidate = precision.coarsen(location, after: lastSent)
        switch policy.step(for: candidate, lastSent: lastSent, lastSentAt: lastSentAt, now: stopwatch.elapsed) {
        case .skip:
            if pending != nil {
                log.debug("Dropped a held move: the location came back")
            }
            pending = nil
            log.debug("Left out a location that hadn't moved far enough")
        case .wait:
            let wasWaiting = pending != nil
            pending = location
            log.debug("Holding a move until the minimum interval has passed")
            if !wasWaiting {
                scheduleUpdateTimer()
            }
        case .send:
            pending = nil
            sendLocation(candidate, kind: "move")
        }
    }

    /// When the minimum interval after a held move, or the heartbeat, is due.
    func updateTimerFired() {
        guard state == .sharing, let lastSent else { return }
        let elapsed = stopwatch.elapsed
        if let held = pending, elapsed >= lastSentAt + policy.minimumInterval {
            pending = nil
            let candidate = precision.coarsen(held, after: lastSent)
            if policy.step(for: candidate, lastSent: lastSent, lastSentAt: lastSentAt, now: elapsed) == .send {
                sendLocation(candidate, kind: "held move")
                return
            }
        }
        if elapsed >= lastSentAt + policy.heartbeatInterval {
            let shared = latest.map { precision.coarsen($0, after: lastSent) } ?? lastSent
            sendLocation(shared, kind: "heartbeat")
            return
        }
        scheduleUpdateTimer()
    }

    func sendLocation(_ shared: Location, kind: StaticString) {
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        scheduleUpdateTimer()
        enqueue(.location(shared), kind: kind, role: .location)
    }

    /// Wakes the share when the next held move or heartbeat is due.
    func scheduleUpdateTimer() {
        updateTimer?.cancel()
        let heartbeat = lastSentAt + policy.heartbeatInterval
        let wake = pending == nil ? heartbeat : min(heartbeat, lastSentAt + policy.minimumInterval)
        updateTimer = timer(until: wake, firing: .update)
    }

    /// What a share's timer is for.
    enum TimerEvent {
        /// No recent location came in time for the start `attempt`.
        case firstLocationTimeout(attempt: Int)
        /// The end date of the start `attempt` has come.
        case expiry(attempt: Int)
        /// A held move or a heartbeat is due.
        case update
    }

    /// A task that fires `event` once the share's stopwatch reads `deadline`, at once where it has passed, unless it's
    /// cancelled first. Each caller reads the stopwatch once for its deadlines, so a clock moving meanwhile can't move
    /// one.
    func timer(until deadline: Duration, firing event: TimerEvent) -> Task<Void, Never> {
        Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self.fire(event)
        }
    }

    func fire(_ event: TimerEvent) async {
        switch event {
        case .firstLocationTimeout(let attempt): firstLocationTimedOut(attempt: attempt)
        case .expiry(let attempt): await expire(attempt: attempt)
        case .update: updateTimerFired()
        }
    }
}
