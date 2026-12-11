import Foundation
import NamusKitCore
import Synchronization

/// Where a live location model keeps the shares on, in the app's key-value store, so it can carry them on after the
/// app relaunches: each share's recipient, end date, precision and next sequence number.
///
/// It writes the whole list under one key at each change, under its lock, so writes from several shares never cross.
final class ShareJournal: Sendable {
    private let store: any KeyValueStore
    private let key: String
    private let log: Log
    private let shares = Mutex<[UUID: SavedShare]?>(nil)

    /// Creates a journal.
    ///
    /// - Parameters:
    ///   - store: The app's key-value store.
    ///   - key: The key the shares are saved under.
    ///   - log: The model's log.
    init(store: any KeyValueStore, key: String, log: Log) {
        self.store = store
        self.key = key
        self.log = log
    }

    /// The shares saved, oldest first. Damaged data, or data a newer version wrote, is removed, since no share can be
    /// carried on from it.
    func load() -> [SavedShare] {
        shares.withLock { shares in
            let loaded = loaded(&shares)
            return loaded.values.sorted { $0.startDate < $1.startDate }
        }
    }

    /// Saves `share`, replacing one with its identifier.
    func save(_ share: SavedShare) {
        change { $0[share.id] = share }
    }

    /// Notes that the next update of share `id` takes `sequence`, if that's later than the one saved.
    func recordNextSequence(_ sequence: Int, for id: UUID) {
        change { shares in
            guard let saved = shares[id], saved.nextSequence < sequence else { return }
            shares[id]?.nextSequence = sequence
        }
    }

    /// Removes share `id`. Does nothing when none is saved under it.
    func remove(_ id: UUID) {
        change { $0[id] = nil }
    }

    private func change(_ body: (inout [UUID: SavedShare]) -> Void) {
        shares.withLock { shares in
            var current = loaded(&shares)
            let before = current
            body(&current)
            guard current != before else { return }
            shares = current
            write(current)
        }
    }

    /// The shares, read from the store the first time.
    private func loaded(_ shares: inout [UUID: SavedShare]?) -> [UUID: SavedShare] {
        if let shares {
            return shares
        }
        var read: [UUID: SavedShare] = [:]
        if let data = store.load(key) {
            do {
                read = Dictionary(try SavedShares.decode(data).map { ($0.id, $0) }) { _, last in last }
                log.debug("Read \(read.count) saved shares")
            } catch {
                log.warning("Removed saved shares that couldn't be read: \(error)")
                store.remove(key)
            }
        }
        shares = read
        return read
    }

    private func write(_ shares: [UUID: SavedShare]) {
        guard !shares.isEmpty else {
            store.remove(key)
            log.debug("No shares on to keep: removed the saved ones")
            return
        }
        do {
            store.save(try SavedShares.encode(Array(shares.values)), to: key)
            log.debug("Saved \(shares.count) shares")
        } catch {
            log.error("Couldn't save the shares: \(error)")
        }
    }
}
