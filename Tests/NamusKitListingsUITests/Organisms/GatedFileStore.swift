import Foundation
import NamusKitCore
import Synchronization

/// A file store that holds the first write to a path containing `pathPart` until the test opens it, as a slow disk
/// does, so a test can act while the code under test is in the middle of its work. It keeps its files in memory.
///
/// The held write blocks the thread that makes it, as a real disk write does; the test waits for ``held`` without
/// blocking, and ``open()`` lets the write go on.
final class GatedFileStore: FileStore {
    /// Yields once the held write has started.
    let held: AsyncStream<Void>

    private let base = InMemoryFileStore()
    private let pathPart: String
    private let isArmed = Mutex(true)
    private let gate = DispatchSemaphore(value: 0)
    private let heldContinuation: AsyncStream<Void>.Continuation

    /// Creates a store that holds the first write to a path containing `pathPart`.
    init(holding pathPart: String) {
        self.pathPart = pathPart
        (held, heldContinuation) = AsyncStream.makeStream(of: Void.self)
    }

    /// Lets the held write go on.
    func open() {
        gate.signal()
    }

    func save(_ data: Data, to path: String) throws {
        let holds = path.contains(pathPart) && isArmed.withLock { isArmed in
            defer { isArmed = false }
            return isArmed
        }
        if holds {
            heldContinuation.yield()
            // A test that never opens the gate fails at its time limit; the write then goes on rather than holding a
            // thread for good.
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
        try base.removeAll()
    }
}
