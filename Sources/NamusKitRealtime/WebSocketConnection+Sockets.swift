import Foundation
import NamusKitCore

extension WebSocketConnection {
    // MARK: - Attempts

    /// Starts an attempt to open a socket, in place of any attempt or wait before it.
    func beginAttempt() {
        retry?.task.cancel()
        retry = nil
        attempt?.task.cancel()
        attempt = makeAttempt()
        transition(to: .connecting)
    }

    /// Opens a socket and authenticates it, then reports back with the attempt's ID.
    func makeAttempt() -> Attempt {
        lastID += 1
        let id = lastID
        let openTimeout = configuration.openTimeout(afterFailures: failures)
        let task = Task { [weak self, opening] in
            let outcome = await opening.open(within: openTimeout)
            guard let self else {
                if case .success(let opened) = outcome {
                    opened.socket.close()
                }
                return
            }
            await self.attemptFinished(id, outcome)
        }
        return Attempt(id: id, startedAt: timeline.now, task: task)
    }

    /// Takes the outcome of an attempt or a handover; one given up on meanwhile only has its socket closed.
    func attemptFinished(_ id: UInt64, _ outcome: Result<SocketOpening.Opened, RealtimeError>) {
        if let attempt, attempt.id == id {
            self.attempt = nil
            switch outcome {
            case .success(let opened):
                note(.info, "Open after \(failures + 1) attempt(s)")
                failures = 0
                activate(opened, startedAt: attempt.startedAt)
                transition(to: .open)
                pumpWrites()
            case .failure(let error):
                failures += 1
                note(.notice, "Attempt \(failures) failed: \(error)")
                scheduleRetry(after: error)
            }
        } else if let handover, handover.id == id {
            self.handover = nil
            switch outcome {
            case .success(let opened):
                completeHandover(to: opened, startedAt: handover.startedAt)
            case .failure(let error):
                note(.notice, "The socket on the new network failed (\(error)); the old one carries on")
            }
        } else if case .success(let opened) = outcome {
            opened.socket.close()
        }
    }

    /// Waits before the next attempt, or for a network, or closes the connection when the failure is final or the
    /// policy's attempts have run out.
    func scheduleRetry(after error: RealtimeError) {
        let randomUnit = Double.random(in: 0..<1)
        guard let delay = configuration.retryDelay(after: error, failures: failures, randomUnit: randomUnit) else {
            note(.warning, "Closed after \(failures) failed attempt(s): \(error)")
            shutDown(error)
            return
        }
        guard network.isAvailable else {
            note(.info, "No network: waiting for one")
            transition(to: .waitingForNetwork)
            return
        }
        lastID += 1
        let id = lastID
        let task = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(for: delay)
            } catch {
                return
            }
            await self?.retryDue(id)
        }
        retry = Scheduled(id: id, task: task)
        note(.info, "Retrying in \(delay)")
        transition(to: .waitingToRetry(until: Date.now.addingTimeInterval(delay / .seconds(1)), after: error))
    }

    func retryDue(_ id: UInt64) {
        guard retry?.id == id else {
            return
        }
        retry = nil
        beginAttempt()
    }

    // MARK: - Open sockets

    /// Makes `opened` the socket that carries the traffic: what it forwarded first, then what it receives.
    func activate(_ opened: SocketOpening.Opened, startedAt: Duration) {
        for message in opened.forwarded {
            inbox.yield(message)
        }
        lastID += 1
        let id = lastID
        let socket = opened.socket
        let receiving = Task { [weak self, inbox] in
            while true {
                do throws(RealtimeError) {
                    let message = try await socket.receive()
                    inbox.yield(message)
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
            receiving: receiving,
            heartbeat: startHeartbeat(linkID: id, socket: socket)
        )
    }

    /// Pings `socket` while it's open, and reports it failed when the pings say it's dead.
    func startHeartbeat(linkID: UInt64, socket: any WebSocket) -> Task<Void, Never>? {
        guard let interval = configuration.heartbeatInterval, interval > .zero else {
            return nil
        }
        let missedLimit = configuration.missedHeartbeatLimit
        return Task { [weak self, timeline] in
            let failure = await Heartbeat.run(on: socket, every: interval, missedLimit: missedLimit, timeline: timeline)
            if let failure {
                await self?.linkFailed(linkID, failure)
            }
        }
    }

    /// Takes a socket that failed: a draining one is just closed; the open one is closed, and the connection
    /// reconnects, carried on by a handover already opening when there is one.
    func linkFailed(_ id: UInt64, _ error: RealtimeError) {
        if let link = draining.removeValue(forKey: id) {
            link.shutDown()
            return
        }
        guard let link = active, link.id == id else {
            return
        }
        active = nil
        link.shutDown()
        note(.notice, "The socket failed: \(error)")
        if let handover {
            self.handover = nil
            attempt = handover
            transition(to: .connecting)
            return
        }
        failures = 1
        scheduleRetry(after: error)
    }

    // MARK: - State

    /// Ends everything the connection runs, fails the waiting messages with `reason`, and closes with it.
    func shutDown(_ reason: RealtimeError) {
        attempt?.task.cancel()
        attempt = nil
        handover?.task.cancel()
        handover = nil
        retry?.task.cancel()
        retry = nil
        settling?.task.cancel()
        settling = nil
        watching?.cancel()
        watching = nil
        active?.shutDown()
        active = nil
        for link in draining.values {
            link.shutDown()
        }
        draining = [:]
        if write != nil, write?.failsWith == nil {
            write?.failsWith = reason
        }
        failures = 0
        transition(to: .closed(reason))
        for item in outbox.removeAll() {
            item.finish(.failure(reason))
        }
    }

    func transition(to newState: State) {
        if newState != state {
            note(.debug, "Now \(public: newState)")
        }
        broadcast.publish(newState)
    }

    func note(_ level: LogLevel, _ message: @autoclosure () -> LogMessage) {
        log?.log(level: level, message())
    }
}
