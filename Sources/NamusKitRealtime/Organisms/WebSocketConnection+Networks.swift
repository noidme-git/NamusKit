import NamusKitCore

extension WebSocketConnection {
    // MARK: - Following the network

    func startWatchingNetwork() {
        guard watching == nil, let networkMonitor else {
            return
        }
        watching = Task { [weak self, networkMonitor] in
            for await path in networkMonitor.pathUpdates() {
                guard let self else {
                    return
                }
                await self.pathChanged(path)
            }
        }
    }

    /// Takes a new path: a lost network pauses the retries, a network back resumes them, and a change that holds
    /// moves the connection over.
    func pathChanged(_ path: NetworkPath) {
        let change = network.observe(path, at: stopwatch.elapsed)
        note(.debug, "The network path is now \(public: path.logName)")
        scheduleSettling()
        switch state {
        case .waitingToRetry where !path.isAvailable:
            retry?.task.cancel()
            retry = nil
            note(.notice, "No network: waiting for one")
            transition(to: .waitingForNetwork)
        case .waitingForNetwork where path.isAvailable:
            note(.info, "A network came: trying again")
            retryWithoutBackoff()
        default:
            break
        }
        if let change {
            networkChanged(since: change)
        }
    }

    /// Waits for a pending network change to hold for the settle time.
    func scheduleSettling() {
        settling?.task.cancel()
        settling = nil
        guard let deadline = network.settleDeadline else {
            return
        }
        note(.debug, "A new network: waiting until it holds for \(configuration.networkSettleTime)")
        lastID += 1
        let id = lastID
        let task = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.settleDue(id)
        }
        settling = Scheduled(id: id, task: task)
    }

    func settleDue(_ id: UInt64) {
        guard settling?.id == id else {
            return
        }
        settling = nil
        if let change = network.settle(at: stopwatch.elapsed) {
            note(.debug, "The new network held")
            networkChanged(since: change)
        } else {
            scheduleSettling()
        }
    }

    /// Moves the connection to the network the device has used since `since`. A socket or an attempt that started
    /// before then went out on the old network: an open socket is handed over, an attempt is started again, and a
    /// wait ends at once, unless the server asked to wait. One that started since is already on the new network, and
    /// carries on.
    func networkChanged(since: Duration) {
        lastNetworkChange = since
        switch state {
        case .open:
            guard let active, active.startedAt < since else {
                return
            }
            if let handover {
                guard handover.startedAt < since else {
                    return
                }
                handover.task.cancel()
            }
            cancelHandoverRetry()
            note(.info, "The network changed: opening a socket on the new one before closing the old one")
            handover = makeAttempt()
        case .connecting:
            guard let attempt, attempt.startedAt < since else {
                return
            }
            note(.info, "The network changed: starting the attempt again on the new one")
            failures = 0
            beginAttempt()
        case .waitingToRetry, .waitingForNetwork:
            note(.info, "The network changed: trying again")
            retryWithoutBackoff()
        case .closed:
            break
        }
    }

    // MARK: - Following the network route

    func startWatchingNetworkRoute() {
        guard watchingRoute == nil else {
            return
        }
        let changes = opening.connector.networkRouteChanges()
        watchingRoute = Task { [weak self] in
            for await _ in changes {
                guard let self else {
                    return
                }
                await self.networkRouteChanged()
            }
        }
    }

    /// Leaves the old network route at once. Every socket open, opening or still draining after a handover took it, so
    /// each closes before one opens on the new route, and nothing more goes out the old way: no make-before-break, as
    /// when a private switch is turned on, what went out directly must stop. A wait for the next attempt goes on, as
    /// that attempt asks for the new route; only the sockets still draining are left to close then.
    func networkRouteChanged() {
        switch state {
        case .open, .connecting:
            note(.notice, "The network route changed: closing its sockets before opening one on the new route")
            closeSockets()
            failures = 0
            beginAttempt()
        case .waitingToRetry, .waitingForNetwork:
            note(.notice, "The network route changed while waiting: closing \(draining.count) socket(s) still draining")
            closeSockets()
        case .closed:
            break
        }
    }

    // MARK: - Handing over

    /// Moves the traffic to the socket opened on the new network, and lets the old one drain.
    func completeHandover(to opened: SocketOpening.Opened, startedAt: Duration) {
        cancelHandoverRetry()
        let previous = active
        activate(opened, startedAt: startedAt)
        if let previous {
            drain(previous)
        } else {
            transition(to: .open)
        }
        note(.info, "Moved to the socket on the new network")
        pumpWrites()
    }

    /// Takes a handover whose socket failed: the old socket carries on, but its network may be gone without its socket
    /// having noticed, so it's pinged at once, and the handover is tried again under the retry policy while the old
    /// socket is still on the old network.
    func handoverFailed(_ error: RealtimeError) {
        handoverFailures += 1
        note(.warning, "The socket on the new network failed, \(handoverFailures) in a row: \(public: error)")
        checkActiveSocket()
        handoverRetry?.task.cancel()
        handoverRetry = nil
        let randomUnit = Double.random(in: 0..<1)
        guard let delay = configuration.retryDelay(after: error, failures: handoverFailures, randomUnit: randomUnit)
        else {
            note(.notice, "Not trying the new network again: the old socket carries on")
            return
        }
        note(.debug, "Trying the new network again in \(delay)")
        lastID += 1
        let id = lastID
        let deadline = stopwatch.elapsed + delay
        let task = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.handoverRetryDue(id)
        }
        handoverRetry = Scheduled(id: id, task: task)
    }

    func handoverRetryDue(_ id: UInt64) {
        guard handoverRetry?.id == id else {
            return
        }
        handoverRetry = nil
        guard state == .open, handover == nil, network.isAvailable, let active, let lastNetworkChange,
              active.startedAt < lastNetworkChange else {
            note(.debug, "No handover to try again: the connection moved on meanwhile")
            return
        }
        note(.info, "Trying the new network again")
        handover = makeAttempt()
    }

    func cancelHandoverRetry() {
        handoverRetry?.task.cancel()
        handoverRetry = nil
        handoverFailures = 0
    }

    /// Pings the open socket once, and takes it as failed when the ping says it's dead.
    func checkActiveSocket() {
        guard var link = active else {
            return
        }
        link.check?.cancel()
        let id = link.id
        let socket = link.socket
        let activity = link.activity
        let timeout = configuration.socketCheckTimeout
        note(.debug, "Pinging the old socket, in case its network is gone")
        link.check = Task { [weak self, stopwatch, log] in
            if let failure = await Heartbeat.check(socket, activity: activity, within: timeout, stopwatch: stopwatch) {
                await self?.linkFailed(id, failure)
            } else if !Task.isCancelled {
                log.debug("The old socket answered: it carries on")
            }
        }
        active = link
    }

    /// Lets an old socket deliver what the server sent it for the drain time, without pinging it, then closes it.
    func drain(_ link: Link) {
        var link = link
        link.heartbeat?.cancel()
        link.heartbeat = nil
        link.check?.cancel()
        link.check = nil
        let id = link.id
        let drainTime = configuration.handoverDrainTime
        let drainEnd = stopwatch.elapsed + drainTime
        link.drainTimer = Task { [weak self, stopwatch] in
            do {
                try await stopwatch.sleep(until: drainEnd)
            } catch {
                return
            }
            await self?.drainEnded(id)
        }
        draining[id] = link
        note(.debug, "Letting the old socket drain for \(drainTime)")
    }

    func drainEnded(_ id: UInt64) {
        guard let link = draining.removeValue(forKey: id) else {
            return
        }
        note(.debug, "Closed the drained socket")
        link.shutDown()
    }
}
