import Foundation
import NamusKitCore

// What happens to entries: making room, failing, forgetting and remembering them, reporting their states, and
// saving, removing and loading them.
extension Outbox {
    // MARK: Bookkeeping

    /// Makes room for `key`'s item when its destination holds more than the policy allows, pushing out the least
    /// urgent of the others, the oldest first.
    func makeRoom(besides key: Key) {
        let limit = max(1, policy.maximumItemsPerDestination)
        let others = entries.values.filter { $0.item.destination == key.destination && $0.key != key }
        guard others.count >= limit else { return }
        let victims = others
            .sorted { ($0.item.priority, $0.addedAt, $0.sequence) < ($1.item.priority, $1.addedAt, $1.sequence) }
            .prefix(others.count - limit + 1)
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
        log?.notice("\(redacted: key.id) for \(redacted: key.destination) failed: \(public: state.logName)")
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

    func update(_ key: Key, _ state: DeliveryState) -> Update {
        Update(id: key.id, destination: key.destination, state: state)
    }

    func publish(_ update: Update) {
        for continuation in subscribers.values {
            continuation.yield(update)
        }
    }

    func unsubscribe(_ id: UInt64) {
        subscribers[id] = nil
    }

    // MARK: Saving

    func save(_ entry: Entry) {
        do {
            try files.save(entry)
        } catch {
            log?.warning("Couldn't save \(redacted: entry.item.id) for \(redacted: entry.item.destination): \(error)")
        }
    }

    func removeFile(_ key: Key) {
        do {
            try files.remove(key)
        } catch {
            log?.warning("Couldn't remove the saved \(redacted: key.id) for \(redacted: key.destination): \(error)")
        }
    }

    func removeFile(named name: String) {
        do {
            try files.remove(named: name)
        } catch {
            log?.warning("Couldn't remove a saved item: \(error)")
        }
    }

    /// Takes in the items an earlier run saved, besides those this run added, finished or cancelled already.
    func loadSavedEntries() throws {
        var loadedCount = 0
        for file in try files.loadAll() {
            switch file.content {
            case .entry(let entry):
                let key = entry.key
                let name = EntryFiles.name(for: key)
                if entries[key] != nil {
                    // Added again in this run, and saved under its own name.
                    if file.name != name {
                        removeFile(named: file.name)
                    }
                    continue
                }
                if recentStates[key] != nil || destinationsCancelledBeforeLoading.contains(key.destination) {
                    removeFile(named: file.name)
                    continue
                }
                entries[key] = entry
                nextSequence = max(nextSequence, entry.sequence &+ 1)
                if file.name != name {
                    removeFile(named: file.name)
                    save(entry)
                }
                loadedCount += 1
            case .newerVersion(let version):
                log?.notice("Kept a saved item of version \(version), newer than this outbox reads")
            case .unreadable(let error):
                log?.warning("Removed a saved item that can't be read: \(error)")
                removeFile(named: file.name)
            }
        }
        destinationsCancelledBeforeLoading = []
        log?.info("Loaded \(loadedCount) saved items")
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
