import Foundation
import NamusKitCore

// Following the location while a share starts and while it's on: what each update does, and the timers that send a
// held move, a heartbeat and the end.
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

    /// Follows the source's updates, and gives the first location its time limit.
    func startFollowing() {
        startResult = nil
        let updates = source.locationUpdates()
        watching = Task {
            for await update in updates {
                await self.receive(update)
            }
            await self.sourceEnded()
        }
        let deadline = stopwatch.elapsed + policy.firstLocationTimeout
        firstLocationTimer = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            self.firstLocationTimedOut()
        }
    }

    func receive(_ update: LocationUpdate) async {
        switch update {
        case .authorizationChanged(let authorization):
            await authorizationChanged(to: authorization)
        case .unavailable:
            log.debug("The location is unavailable for now")
        case .location(let location):
            guard policy.isFresh(location, now: now()) else {
                log.debug("Left out a location older than the maximum age")
                return
            }
            switch state {
            case .starting: await sendFirst(location)
            case .sharing: await consider(location)
            case .ready, .ended: break
            }
        }
    }

    /// Ends the share, or its start, when the person stops letting the app have their location.
    func authorizationChanged(to authorization: LocationAuthorization) async {
        log.notice("Location permission changed to \(public: authorization.logName)")
        guard !authorization.allowsUpdates else { return }
        switch state {
        case .starting: failStart(.notAuthorized(authorization.access), endingAs: .authorizationRevoked)
        case .sharing: await end(.authorizationRevoked)
        case .ready, .ended: break
        }
    }

    func sendFirst(_ location: Location) async {
        guard !isSendingFirst else {
            // The first update is on its way: this one waits for it.
            pending = location
            return
        }
        isSendingFirst = true
        let shared = precision.coarsen(location, after: nil)
        let sent = await send(.location(shared), kind: "first").value
        isSendingFirst = false
        guard state == .starting else { return }
        guard sent else {
            failStart(.sendFailed, endingAs: .stopped)
            return
        }
        firstLocationTimer?.cancel()
        firstLocationTimer = nil
        latest = location
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        setState(.sharing)
        startExpiry()
        scheduleUpdateTimer()
        finishStart(.success(()))
        if let next = pending {
            pending = nil
            await consider(next)
        }
    }

    /// Sends `location` if it moved far enough and the minimum interval has passed, holds it if it came too soon, and
    /// leaves it out if it didn't move.
    func consider(_ location: Location) async {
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
            await sendLocation(candidate, kind: "move")
        }
    }

    /// When the minimum interval after a held move, or the heartbeat, is due.
    func updateTimerFired() async {
        guard state == .sharing, let lastSent else { return }
        let elapsed = stopwatch.elapsed
        if let held = pending, elapsed >= lastSentAt + policy.minimumInterval {
            pending = nil
            let candidate = precision.coarsen(held, after: lastSent)
            if policy.step(for: candidate, lastSent: lastSent, lastSentAt: lastSentAt, now: elapsed) == .send {
                await sendLocation(candidate, kind: "held move")
                return
            }
        }
        if elapsed >= lastSentAt + policy.heartbeatInterval {
            let shared = latest.map { precision.coarsen($0, after: lastSent) } ?? lastSent
            await sendLocation(shared, kind: "heartbeat")
            return
        }
        scheduleUpdateTimer()
    }

    func sendLocation(_ shared: Location, kind: StaticString) async {
        lastSent = shared
        lastSentAt = stopwatch.elapsed
        scheduleUpdateTimer()
        _ = await send(.location(shared), kind: kind).value
    }

    /// Wakes the share when the next held move or heartbeat is due.
    func scheduleUpdateTimer() {
        updateTimer?.cancel()
        let heartbeat = lastSentAt + policy.heartbeatInterval
        let wake = pending == nil ? heartbeat : min(heartbeat, lastSentAt + policy.minimumInterval)
        updateTimer = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: wake)
            } catch {
                return
            }
            await self.updateTimerFired()
        }
    }

    func startExpiry() {
        guard let endDate else { return }
        let deadline = stopwatch.elapsed + remaining(until: endDate)
        expiry = Task { [stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self.end(.expired)
        }
    }
}
