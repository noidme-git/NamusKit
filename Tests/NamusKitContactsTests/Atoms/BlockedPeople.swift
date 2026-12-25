import NamusKitIdentity
import Synchronization

/// The people an app blocks, as a store's `isBlocked` asks: a set the test changes as it goes, read at once from any
/// thread, as an app's block list is.
final class BlockedPeople: Sendable {
    private let people: Mutex<Set<Fingerprint>>

    /// Blocks `people` to begin with; nobody by default.
    init(_ people: Set<Fingerprint> = []) {
        self.people = Mutex(people)
    }

    /// Whether `id`'s person is blocked: what the store's `isBlocked` answers.
    func contains(_ id: Fingerprint) -> Bool {
        people.withLock { $0.contains(id) }
    }

    /// Blocks `id`'s person.
    func block(_ id: Fingerprint) {
        people.withLock { _ = $0.insert(id) }
    }

    /// Unblocks `id`'s person.
    func unblock(_ id: Fingerprint) {
        people.withLock { _ = $0.remove(id) }
    }
}
