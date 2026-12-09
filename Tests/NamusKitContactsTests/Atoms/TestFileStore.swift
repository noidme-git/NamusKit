import Foundation
import NamusKitCore
import Synchronization

/// Core's in-memory file store, with switches that make it act like a locked device or a full disk, and a count of
/// its writes. Paths follow the same rules as every other file store, because the files live in an
/// ``InMemoryFileStore``.
final class TestFileStore: FileStore {
    /// What the store throws while it's locked or refusing writes.
    struct Unavailable: Error, Equatable {}

    private struct Faults {
        var isLocked = false
        var refusesWrites = false
        var saveCount = 0
    }

    private let files = InMemoryFileStore()
    private let faults = Mutex(Faults())

    func load(_ path: String) throws -> Data? {
        try checkReadable()
        return try files.load(path)
    }

    func save(_ data: Data, to path: String) throws {
        try checkWritable()
        try files.save(data, to: path)
        faults.withLock { $0.saveCount += 1 }
    }

    func remove(_ path: String) throws {
        try checkWritable()
        try files.remove(path)
    }

    func contentsOfDirectory(at path: String) throws -> [String] {
        try checkReadable()
        return try files.contentsOfDirectory(at: path)
    }

    func removeAll() throws {
        try checkWritable()
        try files.removeAll()
    }

    /// Whether every read and write throws, like protected files while the device is locked.
    var isLocked: Bool {
        get { faults.withLock { $0.isLocked } }
        set { faults.withLock { $0.isLocked = newValue } }
    }

    /// Whether every write throws while reads still work, like a full disk.
    var refusesWrites: Bool {
        get { faults.withLock { $0.refusesWrites } }
        set { faults.withLock { $0.refusesWrites = newValue } }
    }

    /// How many saves succeeded.
    var saveCount: Int {
        faults.withLock { $0.saveCount }
    }

    /// The file at `path`, read or planted directly, whatever the switches say.
    subscript(path: String) -> Data? {
        get { try? files.load(path) }
        set {
            if let newValue {
                try? files.save(newValue, to: path)
            } else {
                try? files.remove(path)
            }
        }
    }

    private func checkReadable() throws {
        guard faults.withLock({ $0.isLocked }) == false else { throw Unavailable() }
    }

    private func checkWritable() throws {
        guard faults.withLock({ $0.isLocked == false && $0.refusesWrites == false }) else { throw Unavailable() }
    }
}
