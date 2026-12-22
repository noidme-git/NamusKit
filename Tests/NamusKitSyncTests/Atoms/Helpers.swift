import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Synchronization
import Testing
@testable import NamusKitSync

/// The date test clocks start at, a `ManualClock`'s own: a whole number of seconds, so the dates an outbox works out
/// are exact.
let testStartDate = ManualClock().startDate

/// One day.
let day = Duration.seconds(86_400)

/// The directory outboxes in tests keep their items in, as by default.
let outboxDirectory = "outbox"

extension Outbox.Policy {
    /// The standard policy without jitter, so every wait is exact: retries after 1, 2, 4… seconds.
    static var exact: Self {
        Outbox.Policy(backoff: Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(300), jitter: 0))
    }
}

/// An outbox for a test: an in-memory store unless one is given, exact waits unless a policy is given, a `now` that
/// follows the test clock, and jitter from `randomUnit`.
func makeOutbox(
    _ transports: [any Outbox.Transport],
    store: any FileStore = InMemoryFileStore(),
    policy: Outbox.Policy = .exact,
    clock: ManualClock = ManualClock(),
    randomUnit: @escaping @Sendable () -> Double = { 0 },
    log: Log = .disabled
) -> Outbox {
    Outbox(
        transports: transports,
        store: store,
        policy: policy,
        clock: clock,
        now: { clock.date },
        randomUnit: randomUnit,
        log: log
    )
}

/// An item whose payload is its ID.
func item(
    _ id: String,
    to destination: String = "ana",
    priority: Outbox.Priority = .normal,
    expirationDate: Date? = nil
) -> Outbox.Item {
    Outbox.Item(
        id: id,
        destination: destination,
        payload: Data(id.utf8),
        priority: priority,
        expirationDate: expirationDate
    )
}

/// An update of the item `id` to `state`.
func update(_ id: String, _ state: DeliveryState, to destination: String = "ana") -> Outbox.Update {
    Outbox.Update(id: id, destination: destination, state: state)
}

extension AsyncStream.Iterator {
    /// The next `count` elements, waiting for them; fewer only when the stream ends.
    mutating func next(_ count: Int) async -> [Element] {
        var elements: [Element] = []
        while elements.count < count, let element = await next() {
            elements.append(element)
        }
        return elements
    }
}

/// Waits, yielding to other tasks, until `condition` holds.
func waitUntil(_ condition: () async -> Bool) async {
    while await condition() == false {
        await Task.yield()
    }
}

/// The names of the files an outbox keeps in `store`.
func savedNames(in store: some FileStore) throws -> [String] {
    try store.contentsOfDirectory(at: outboxDirectory)
}

/// A file store that can't be read or written while it's locked, as a device's protected files can't before the
/// first unlock.
final class LockableFileStore: FileStore {
    private let base = InMemoryFileStore()
    private let isLocked = Mutex(true)

    /// Lets the store be read and written.
    func unlock() {
        isLocked.withLock { $0 = false }
    }

    /// Stops the store from being read or written, as when the device restarts.
    func lock() {
        isLocked.withLock { $0 = true }
    }

    func load(_ path: String) throws -> Data? {
        try checkUnlocked()
        return try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try checkUnlocked()
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        try checkUnlocked()
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try checkUnlocked()
        return try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try checkUnlocked()
        base.removeAll()
    }

    private func checkUnlocked() throws {
        if isLocked.withLock({ $0 }) {
            throw CoreError.deviceLocked
        }
    }
}

/// A file store whose files can be read and written but not removed, as on a disk that refuses deletions.
final class UnremovableFileStore: FileStore {
    private let base = InMemoryFileStore()

    func load(_ path: String) throws -> Data? {
        try base.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try base.save(data, to: path)
    }

    func remove(_ path: String) throws {
        throw CoreError.permissionDenied
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        throw CoreError.permissionDenied
    }
}

/// A date a test sets by hand, which can go back as a device's clock can when it's set.
final class ManualDate: Sendable {
    private let date = Mutex(testStartDate)

    /// The date now.
    var now: Date {
        date.withLock { $0 }
    }

    /// Moves the date by `seconds`, back for a negative number.
    func move(by seconds: TimeInterval) {
        date.withLock { $0 = $0.addingTimeInterval(seconds) }
    }
}
