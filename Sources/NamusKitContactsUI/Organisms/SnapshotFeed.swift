import NamusKitContacts
import NamusKitCore

/// Follows a contact store for a screen model: reads what it holds now, then each change, until it's stopped.
///
/// It writes under the category of the model that owns it.
@MainActor
final class SnapshotFeed {
    private let log: Log
    private var task: Task<Void, Never>?

    /// Creates a feed that writes to `log`, already under its model's category.
    init(log: Log) {
        self.log = log
    }

    isolated deinit {
        task?.cancel()
    }

    /// Whether the feed follows a store now.
    var isFollowing: Bool {
        task != nil
    }

    /// Reads `contacts` now and hands the snapshot to `apply` before it returns, then hands it each change in the
    /// background until ``stop()``. Starting again stops what it followed before.
    ///
    /// - Throws: The store's error when it can't be read, as while the device is locked; the feed follows nothing.
    func start(
        _ contacts: ContactStore,
        apply: @escaping @MainActor @Sendable (ContactStore.Snapshot) -> Void
    ) async throws {
        stop()
        let snapshot: ContactStore.Snapshot
        let updates: AsyncStream<ContactStore.Snapshot>
        do {
            snapshot = try await contacts.snapshot()
            updates = try await contacts.updates()
        } catch {
            log.error("Couldn't read the contacts: \(error)")
            throw error
        }
        apply(snapshot)
        task = Task {
            for await snapshot in updates {
                apply(snapshot)
            }
        }
        log.debug("""
            Following the contacts: \(snapshot.contacts.count) contact(s), \(snapshot.requests.count) request(s)
            """)
    }

    /// Stops following the store. Stopping a feed that follows nothing does nothing.
    func stop() {
        guard let task else { return }
        task.cancel()
        self.task = nil
        log.debug("Stopped following the contacts")
    }
}
