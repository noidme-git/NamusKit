import Foundation
import NamusKitCore
import Synchronization

/// A store whose first save waits until the test lets it go on, as a slow disk or keychain keeps its caller waiting,
/// so a test can look at a store over it while the save is under way. It keeps what it's given in memory, as a file
/// store or a secret store.
///
/// The held save holds the thread that makes it, as a disk's write does; the test waits for ``waitUntilHeld()``
/// without blocking, and ``release()`` lets the save go on. A test that never lets it go fails at its time limit, and
/// the save then goes on by itself, so no thread is held for good.
final class HeldStore: FileStore, SecretStore {
    private let base = InMemoryFileStore()
    private let isArmed = Mutex(true)
    private let gate = DispatchSemaphore(value: 0)
    private let arrivals: AsyncStream<Void>
    private let arrival: AsyncStream<Void>.Continuation

    init() {
        (arrivals, arrival) = AsyncStream.makeStream(of: Void.self)
    }

    /// Waits until the held save has come in, and waits.
    func waitUntilHeld() async {
        for await _ in arrivals {
            return
        }
    }

    /// Lets the held save go on.
    func release() {
        gate.signal()
    }

    func save(_ data: Data, to path: String) throws {
        let holds = isArmed.withLock { isArmed in
            defer { isArmed = false }
            return isArmed
        }
        if holds {
            arrival.yield()
            _ = gate.wait(timeout: .now() + .seconds(60))
        }
        try base.save(data, to: path)
    }

    func load(_ path: String) throws -> Data? {
        try base.load(path)
    }

    func remove(_ path: String) throws {
        try base.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try base.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        base.removeAll()
    }
}
