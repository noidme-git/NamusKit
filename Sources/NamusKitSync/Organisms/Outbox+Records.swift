import Foundation
import NamusKitCore

// What happens to entries: making room, failing, forgetting and remembering them, reporting their states, and
// saving, removing and loading them.
extension Outbox {
    // MARK: Bookkeeping

    /// Makes room for a new item when `destination` holds more items waiting than the policy allows, pushing out
    /// the least urgent of them, the oldest first: possibly the newest item itself. Items a transport keeps only wait
    /// for their receipts, so they don't count and are never pushed out.
    func makeRoom(for destination: String) {
        let limit = max(1, policy.maximumItemsPerDestination)
        let waiting = entries.values.filter { $0.item.destination == destination && !$0.isKept }
        guard waiting.count > limit else { return }
        let victims = waiting
            .sorted { ($0.item.priority, $0.sequence) < ($1.item.priority, $1.sequence) }
            .prefix(waiting.count - limit)
        log.warning("""
            \(waiting.count) items wait for \(redacted: destination), over the \(limit) allowed: pushing out \
            \(victims.count)
            """)
        for victim in victims {
            fail(victim.key, .evicted)
        }
    }

    /// Gives up on `key`'s item.
    func fail(_ key: Key, _ reason: DeliveryState.FailureReason) {
        guard entries[key] != nil else { return }
        forget(key)
        let state = DeliveryState.failed(reason)
        remember(state, for: key)
        log.error("\(redacted: key.id) for \(redacted: key.destination) failed: \(public: state.logName)")
        publish(update(key, state))
    }

    /// Takes `key`'s item out of the outbox and off the store, and cancels its send. The send's destination stays
    /// busy until its transport returns.
    func forget(_ key: Key) {
        guard let entry = entries.removeValue(forKey: key) else { return }
        if let sendID = entry.sendID {
            sendTasks[sendID]?.cancel()
        }
        removeFile(key)
    }

    /// Remembers the state `key`'s item ended in, forgetting the oldest such state when memory is full.
    func remember(_ state: DeliveryState, for key: Key) {
        if let forgotten = recentKeys.insert(key).forgotten {
            recentStates[forgotten] = nil
        }
        recentStates[key] = state
    }

    /// A stream of every change in an item's state from now on, in the order they happen.
    ///
    /// Each update carries the item's state now, so show the latest: an item added again after it failed starts
    /// over. Each call makes a stream of its own, so several screens can follow the outbox at once. A stream ends
    /// when the task iterating it is cancelled, or when the outbox is released.
    public func updates() -> AsyncStream<Update> {
        let (stream, continuation) = AsyncStream.makeStream(of: Update.self)
        lastSubscriberID &+= 1
        let id = lastSubscriberID
        subscribers[id] = continuation
        log.debug("A reader follows the updates: \(subscribers.count) in all")
        continuation.onTermination = { [weak self] _ in
            guard let self else { return }
            Task { await self.unsubscribe(id) }
        }
        return stream
    }

    func update(_ key: Key, _ state: DeliveryState) -> Update {
        Update(id: key.id, destination: key.destination, state: state)
    }

    func publish(_ update: Update) {
        for continuation in subscribers.values {
            continuation.yield(update)
        }
    }

    func unsubscribe(_ id: UInt64) {
        guard subscribers.removeValue(forKey: id) != nil else { return }
        log.debug("A reader stopped following the updates: \(subscribers.count) left")
    }

    // MARK: Saving

    func save(_ entry: Entry) {
        do {
            try files.save(entry)
        } catch {
            log.error("Couldn't save \(redacted: entry.item.id) for \(redacted: entry.item.destination): \(error)")
        }
    }

    func removeFile(_ key: Key) {
        do {
            try files.remove(key)
        } catch {
            log.error("Couldn't remove the saved \(redacted: key.id) for \(redacted: key.destination): \(error)")
        }
    }

    func removeFile(named name: String) {
        do {
            try files.remove(named: name)
        } catch {
            log.error("Couldn't remove a saved item: \(error)")
        }
    }

    /// What an earlier run saved for `key`'s item, read before the outbox has loaded the rest, or nil when there's
    /// nothing to go on from: no saved entry, one the app cancelled, or one that can't be read now, which the load
    /// then decides about.
    func savedEntryBeforeLoading(_ key: Key) -> Entry? {
        guard !requestsBeforeLoading.cancels(key) else { return nil }
        do {
            guard case .entry(var entry) = try files.load(key) else { return nil }
            if requestsBeforeLoading.resentDestinations.contains(key.destination) {
                _ = entry.requestResend()
            }
            return entry
        } catch {
            requestsBeforeLoading.unreadKeys.insert(key)
            log.warning("Couldn't read the saved \(redacted: key.id) for \(redacted: key.destination) yet: \(error)")
            return nil
        }
    }

    /// Takes in the items an earlier run saved, besides those this run finished or cancelled already.
    ///
    /// An item this run holds already stays as it is: it was added again and went on from its saved copy, or it was
    /// cancelled and added afresh, or nothing was saved for it. Only when its saved copy couldn't be read at the time
    /// does the saved copy win: the outbox wasn't running, so the one in memory hasn't been sent.
    ///
    /// Items added before a load, in this run or in an earlier one that ended before loading, come after the other
    /// saved items in the order of first sends, and are saved in their places; see ``Entry/isAddedBeforeLoading``.
    ///
    /// Then, as ``add(_:)`` does, it takes out the versions later ones replace before it makes room, so a replaced
    /// saved item never pushes out the version that replaces it.
    func loadSavedEntries() throws {
        let savedFiles = try files.loadAll()
        var loaded: [Key: Entry] = [:]
        var sequence: UInt64 = 0
        for file in savedFiles {
            switch file.content {
            case .entry(let entry):
                if !entry.isAddedBeforeLoading {
                    sequence = max(sequence, entry.sequence &+ 1)
                }
                if let entry = takeIn(entry, savedAs: file.name) {
                    loaded[entry.key] = entry
                }
            case .newerVersion(let version):
                log.notice("Kept a saved item of version \(version), newer than this outbox reads")
            case .unreadable(let error):
                log.warning("Removed a saved item that can't be read: \(error)")
                removeFile(named: file.name)
            }
        }

        for (key, entry) in loaded {
            let replaced = entries.updateValue(entry, forKey: key)
            if let replaced, replaced.state != entry.state {
                publish(update(key, entry.state))
            }
        }
        for var entry in entriesAddedBeforeLoading(besides: loaded) {
            entry.sequence = sequence
            entry.isAddedBeforeLoading = false
            sequence &+= 1
            entries[entry.key] = entry
            save(entry)
        }
        nextSequence = max(nextSequence, sequence)
        requestsBeforeLoading = RequestsBeforeLoading()
        log.info("Loaded \(loaded.count) saved items")
        takeOutReplacedItems()
        for destination in Set(loaded.keys.map(\.destination)) {
            makeRoom(for: destination)
        }
    }

    /// The entries added before a load, in the order the load places them: first those of earlier runs that ended
    /// before loading, in the order they were added, which only the dates they were added tell apart across runs;
    /// then this run's own, those `loaded` didn't replace, in the order of their sequences.
    private func entriesAddedBeforeLoading(besides loaded: [Key: Entry]) -> [Entry] {
        let addedKeys = requestsBeforeLoading.addedKeys
        let unplaced = entries.values.filter(\.isAddedBeforeLoading)
        let isThisRuns = { (entry: Entry) in addedKeys.contains(entry.key) && loaded[entry.key] == nil }
        let earlierRuns = unplaced
            .filter { !isThisRuns($0) }
            .sorted { ($0.addedAt, $0.sequence) < ($1.addedAt, $1.sequence) }
        let thisRun = unplaced
            .filter(isThisRuns)
            .sorted { $0.sequence < $1.sequence }
        return earlierRuns + thisRun
    }

    /// The saved `entry`, from the file named `name`, as the outbox is to hold it, or nil when what this run did
    /// replaces it. Removes a file that's no longer needed, and saves an entry kept under its own name.
    private func takeIn(_ entry: Entry, savedAs name: String) -> Entry? {
        var entry = entry
        let key = entry.key
        let requests = requestsBeforeLoading
        let isOwnFile = name == EntryFiles.name(for: key)
        if !isOwnFile {
            removeFile(named: name)
        }
        if requests.cancels(key) || recentStates[key] != nil {
            if isOwnFile, entries[key] == nil {
                removeFile(named: name)
            }
            return nil
        }
        guard entries[key] == nil || requests.unreadKeys.contains(key) else { return nil }
        if requests.resentDestinations.contains(key.destination) {
            _ = entry.requestResend()
        }
        if !isOwnFile {
            save(entry)
        }
        return entry
    }
}

extension Outbox.Priority {
    /// The priority's name, for logs.
    var logName: String {
        switch self {
        case .low: "low"
        case .normal: "normal"
        case .high: "high"
        }
    }
}

extension DeliveryState {
    /// The state's name, for logs.
    var logName: String {
        switch self {
        case .queued: "queued"
        case .sending: "sending"
        case .accepted: "accepted"
        case .failed(.expired): "failed (expired)"
        case .failed(.refused): "failed (refused)"
        case .failed(.evicted): "failed (evicted)"
        case .delivered: "delivered"
        case .read: "read"
        }
    }
}
