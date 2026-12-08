import Foundation
import NamusKitCore
import Synchronization

/// A file store in memory that can act like a locked device or a full disk, and counts its writes.
final class TestFileStore: FileStore {
    /// What the store throws while it's locked or refusing writes.
    struct Unavailable: Error, Equatable {}

    private struct State {
        var files: [String: Data] = [:]
        var isLocked = false
        var refusesWrites = false
        var saveCount = 0
    }

    private let state = Mutex(State())

    func load(_ path: String) throws -> Data? {
        try state.withLock { state in
            guard state.isLocked == false else { throw Unavailable() }
            return state.files[path]
        }
    }

    func save(_ data: Data, to path: String) throws {
        try state.withLock { state in
            guard state.isLocked == false, state.refusesWrites == false else { throw Unavailable() }
            state.files[path] = data
            state.saveCount += 1
        }
    }

    func remove(_ path: String) throws {
        try state.withLock { state in
            guard state.isLocked == false, state.refusesWrites == false else { throw Unavailable() }
            state.files[path] = nil
        }
    }

    func contents(of path: String) throws -> [String] {
        state.withLock { $0.files.keys.sorted() }
    }

    func removeAll() throws {
        state.withLock { $0.files.removeAll() }
    }

    /// Whether every read and write throws, like protected files while the device is locked.
    var isLocked: Bool {
        get { state.withLock { $0.isLocked } }
        set { state.withLock { $0.isLocked = newValue } }
    }

    /// Whether every write throws while reads still work, like a full disk.
    var refusesWrites: Bool {
        get { state.withLock { $0.refusesWrites } }
        set { state.withLock { $0.refusesWrites = newValue } }
    }

    /// How many saves succeeded.
    var saveCount: Int {
        state.withLock { $0.saveCount }
    }

    /// The file at `path`, read or planted directly.
    subscript(path: String) -> Data? {
        get { state.withLock { $0.files[path] } }
        set { state.withLock { $0.files[path] = newValue } }
    }
}
