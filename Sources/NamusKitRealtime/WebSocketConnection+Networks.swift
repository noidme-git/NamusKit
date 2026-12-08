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
        let change = network.observe(path, at: timeline.now)
        scheduleSettling()
        switch state {
        case .waitingToRetry where !path.isAvailable:
            retry?.task.cancel()
            retry = nil
            note(.info, "No network: waiting for one")
            transition(to: .waitingForNetwork)
        case .waitingForNetwork where path.isAvailable:
            note(.info, "A network came: trying again now")
            failures = 0
            beginAttempt()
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
        lastID += 1
        let id = lastID
        let task = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(until: deadline)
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
        if let change = network.settle(at: timeline.now) {
            networkChanged(since: change)
        } else {
            scheduleSettling()
        }
    }

    /// Moves the connection to the network the device has used since `since`. A socket or an attempt that started
    /// before then went out on the old network: an open socket is handed over, an attempt is started again, and a
    /// wait ends at once. One that started since is already on the new network, and carries on.
    func networkChanged(since: Duration) {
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
            note(.info, "The network changed: trying again now")
            failures = 0
            beginAttempt()
        case .closed:
            break
        }
    }

    // MARK: - Handing over

    /// Moves the traffic to the socket opened on the new network, and lets the old one drain.
    func completeHandover(to opened: SocketOpening.Opened, startedAt: Duration) {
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

    /// Lets an old socket deliver what the server sent it for the drain time, without pinging it, then closes it.
    func drain(_ link: Link) {
        var link = link
        link.heartbeat?.cancel()
        link.heartbeat = nil
        let id = link.id
        let drainTime = configuration.handoverDrainTime
        link.drainTimer = Task { [weak self, timeline] in
            do {
                try await timeline.sleep(for: drainTime)
            } catch {
                return
            }
            await self?.drainEnded(id)
        }
        draining[id] = link
    }

    func drainEnded(_ id: UInt64) {
        draining.removeValue(forKey: id)?.shutDown()
    }
}
