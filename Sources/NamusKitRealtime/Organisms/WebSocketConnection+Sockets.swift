import Foundation
import NamusKitCore

extension WebSocketConnection {
    // MARK: - Attempts

    /// Starts an attempt to open a socket, in place of any attempt or wait before it: connecting first, so its socket
    /// never opens while the state still says the connection waits, as the attempt runs off the actor.
    func beginAttempt() {
        retry?.task.cancel()
        retry = nil
        attempt?.task.cancel()
        transition(to: .connecting)
        attempt = makeAttempt()
    }

    /// Opens a socket and authenticates it, then reports back with the attempt's ID.
    func makeAttempt() -> Attempt {
        lastID += 1
        let id = lastID
        let handshakeTimeout = configuration.handshakeTimeout(afterFailures: failures)
        let task = Task { [weak self, opening] in
            let outcome = await opening.open(within: handshakeTimeout)
            guard let self else {
                if case .success(let opened) = outcome {
                    opened.socket.close()
                }
                return
            }
            await self.attemptFinished(id, outcome)
        }
        return Attempt(id: id, startedAt: stopwatch.elapsed, task: task)
    }

    /// Takes the outcome of an attempt or a handover; one given up on meanwhile only has its socket closed.
    func attemptFinished(_ id: UInt64, _ outcome: Result<SocketOpening.Opened, RealtimeError>) {
        if let attempt, attempt.id == id {
            self.attempt = nil
            switch outcome {
            case .success(let opened):
                note(.info, "Open, after \(failures) failed attempt(s) in a row")
                serverWait = nil
                activate(opened, startedAt: attempt.startedAt)
                transition(to: .open)
                pumpWrites()
            case .failure(let error):
                failures += 1
                note(.warning, "Attempt failed, \(failures) in a row: \(public: error)")
                scheduleRetry(after: error)
            }
        } else if let handover, handover.id == id {
            self.handover = nil
            switch outcome {
            case .success(let opened):
                completeHandover(to: opened, startedAt: handover.startedAt)
            case .failure(let error):
                handoverFailed(error)
            }
        } else if case .success(let opened) = outcome {
            note(.debug, "Closed a socket from an attempt given up on meanwhile")
            opened.socket.close()
        }
    }

    /// Waits before the next attempt, or for a network, or closes the connection when the failure is final or the
    /// policy's attempts have run out.
    func scheduleRetry(after error: RealtimeError) {
        let randomUnit = Double.random(in: 0..<1)
        guard let delay = configuration.retryDelay(after: error, failures: failures, randomUnit: randomUnit) else {
            note(.error, "Closed after \(failures) failed attempt(s) in a row: \(public: error)")
            shutDown(error)
            return
        }
        let now = stopwatch.elapsed
        serverWait = configuration.serverRequestedWait(after: error).map { wait in
            ServerWait(until: now + wait, error: error)
        }
        guard network.isAvailable else {
            note(.notice, "No network: waiting for one")
            transition(to: .waitingForNetwork)
            return
        }
        scheduleAttempt(until: now + delay, after: error)
    }

    /// Starts the next attempt once the stopwatch reads `deadline`, showing when that is and why. The deadline stays
    /// where the caller set it from its one reading of the clock, however late the timer's task starts and however far
    /// the clock moves meanwhile, as the connection's other timers do. The state shows the wait before its timer
    /// starts, as it shows an attempt before its socket opens, so whoever sees the timer sees the state too.
    func scheduleAttempt(until deadline: Duration, after error: RealtimeError) {
        retry?.task.cancel()
        // What's left, read with the date it's shown against, so the date is right however far the clock has moved
        // since the caller read it; the deadline doesn't move with it.
        let left = max(deadline - stopwatch.elapsed, .zero)
        note(.debug, "Retrying in \(left)")
        transition(to: .waitingToRetry(until: Date.now.addingTimeInterval(left / .seconds(1)), after: error))
        lastID += 1
        let id = lastID
        let task = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.retryDue(id)
        }
        retry = Scheduled(id: id, task: task)
    }

    func retryDue(_ id: UInt64) {
        guard retry?.id == id else {
            return
        }
        retry = nil
        beginAttempt()
    }

    /// Tries again without the client's own backoff, as a new network makes it moot, but never before the end of a
    /// wait the server asked for.
    func retryWithoutBackoff() {
        failures = 0
        if let serverWait, serverWait.until > stopwatch.elapsed {
            note(.notice, "Waiting out the server's Retry-After")
            scheduleAttempt(until: serverWait.until, after: serverWait.error)
        } else {
            beginAttempt()
        }
    }

    // MARK: - Open sockets

    /// Makes `opened` the socket that carries the traffic: what it forwarded first, then what it receives.
    func activate(_ opened: SocketOpening.Opened, startedAt: Duration) {
        for message in opened.forwarded {
            inbox.add(message)
        }
        lastID += 1
        let id = lastID
        let socket = opened.socket
        let activity = SocketActivity(openedAt: stopwatch.elapsed)
        let receiving = Task { [weak self, inbox, stopwatch, log] in
            while true {
                do throws(RealtimeError) {
                    try await inbox.waitForRoom()
                    let message = try await socket.receive()
                    activity.messageReceived(at: stopwatch.elapsed)
                    log.debug("Received a \(public: message.kind) message")
                    inbox.add(message)
                } catch {
                    await self?.linkFailed(id, error)
                    return
                }
            }
        }
        active = Link(
            id: id,
            socket: socket,
            startedAt: startedAt,
            openedAt: stopwatch.elapsed,
            activity: activity,
            receiving: receiving,
            heartbeat: startHeartbeat(linkID: id, socket: socket, activity: activity)
        )
        if !opened.forwarded.isEmpty {
            note(.debug, "The authentication forwarded \(opened.forwarded.count) message(s)")
        }
    }

    /// Pings `socket` while it's quiet, and reports it failed when the pings say it's dead.
    func startHeartbeat(linkID: UInt64, socket: any WebSocket, activity: SocketActivity) -> Task<Void, Never>? {
        guard let interval = configuration.pingInterval, interval > .zero else {
            return nil
        }
        let missedLimit = configuration.missedPingLimit
        return Task { [weak self, stopwatch, log] in
            let failure = await Heartbeat.run(
                on: socket,
                activity: activity,
                every: interval,
                missedLimit: missedLimit,
                stopwatch: stopwatch,
                log: log
            )
            if let failure {
                await self?.linkFailed(linkID, failure)
            }
        }
    }

    /// Takes a socket that failed: a draining one is just closed; the open one is closed, and the connection
    /// reconnects, carried on by a handover already opening when there is one.
    ///
    /// A socket that dropped before it was open for the stable connection time counts as one more failed attempt in a
    /// row; one that held starts the count again.
    func linkFailed(_ id: UInt64, _ error: RealtimeError) {
        if let link = draining.removeValue(forKey: id) {
            note(.debug, "A draining socket ended: \(public: error)")
            link.shutDown()
            return
        }
        guard let link = active, link.id == id else {
            return
        }
        active = nil
        link.shutDown()
        cancelHandoverRetry()
        let held = stopwatch.elapsed - link.openedAt >= configuration.stableConnectionTime
        failures = held ? 1 : failures + 1
        note(.warning, "The socket failed, \(public: held ? "after holding" : "soon after opening"): \(public: error)")
        if let handover {
            note(.debug, "The socket opening on the new network carries the connection on")
            self.handover = nil
            attempt = handover
            transition(to: .connecting)
            return
        }
        scheduleRetry(after: error)
    }

    // MARK: - State

    /// Ends everything the connection runs, fails the waiting messages with `reason`, and closes with it.
    func shutDown(_ reason: RealtimeError) {
        attempt?.task.cancel()
        attempt = nil
        retry?.task.cancel()
        retry = nil
        settling?.task.cancel()
        settling = nil
        watching?.cancel()
        watching = nil
        watchingRoute?.cancel()
        watchingRoute = nil
        closeSockets()
        if write != nil, write?.failsWith == nil {
            write?.failsWith = reason
        }
        failures = 0
        serverWait = nil
        lastNetworkChange = nil
        transition(to: .closed(reason))
        let waiting = outbox.removeAll()
        if !waiting.isEmpty {
            note(.debug, "Failed \(waiting.count) waiting message(s): \(public: reason)")
        }
        for item in waiting {
            item.finish(.failure(reason))
        }
    }

    /// Closes the open socket, the draining ones and the one a handover is opening, and stops trying a handover again.
    func closeSockets() {
        handover?.task.cancel()
        handover = nil
        cancelHandoverRetry()
        active?.shutDown()
        active = nil
        for link in draining.values {
            link.shutDown()
        }
        draining = [:]
    }

    func transition(to newState: State) {
        if newState != state {
            note(.debug, "Now \(public: newState)")
        }
        broadcast.publish(newState)
    }

    func note(_ level: LogLevel, _ message: @autoclosure () -> LogMessage) {
        log.write(message(), at: level)
    }
}
