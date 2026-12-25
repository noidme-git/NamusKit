import Foundation
import NamusKitCore

/// A file store that fails on demand: it keeps files in another store, and throws the error a test chooses from the
/// operations the test chooses, as a disk does while its files are protected and the device is locked, or when it's
/// full.
///
/// ```swift
/// let files = FaultInjectingFileStore()
/// files.fail([.save], with: CoreError.outOfSpace)
/// await #expect(throws: CoreError.outOfSpace) { try await drafts.save(draft) }
/// ```
///
/// A failed operation changes nothing in the store underneath. A failure the test set comes first; without one, the
/// store underneath applies its own rules, its path rules included. Every call is counted once it returns, failed ones
/// too, so a test that waits for a count, such as with `eventually`, then finds what those calls wrote in the store.
public final class FaultInjectingFileStore: FileStore {
    /// An operation on the store.
    public enum Operation: Sendable, Hashable, CaseIterable {
        /// ``FaultInjectingFileStore/load(_:)``.
        case load
        /// ``FaultInjectingFileStore/save(_:to:)``.
        case save
        /// ``FaultInjectingFileStore/remove(_:)``.
        case remove
        /// ``FaultInjectingFileStore/contentsOfDirectory(at:)``.
        case contentsOfDirectory
        /// ``FaultInjectingFileStore/removeAll()``.
        case removeAll
    }

    private let base: any FileStore
    private let faults = Faults<Operation>()

    /// Creates a store that keeps its files in `base` and doesn't fail until a test says so.
    ///
    /// - Parameter base: Where the files are kept; an empty in-memory store by default.
    public init(_ base: any FileStore = InMemoryFileStore()) {
        self.base = base
    }

    /// Makes every later call to `operations` throw `error`, until ``stopFailing()`` or another call changes it. The
    /// other operations go on as they were.
    ///
    /// - Parameters:
    ///   - operations: The operations that fail; every one by default.
    ///   - error: What they throw, such as `CoreError.deviceLocked` or `CoreError.outOfSpace`.
    public func fail(_ operations: Set<Operation> = Set(Operation.allCases), with error: any Error) {
        faults.fail(operations, with: error)
    }

    /// Makes every operation work again.
    public func stopFailing() {
        faults.removeAll()
    }

    /// How many calls to `operation` have returned, failed calls included. A call still under way isn't counted until
    /// it returns, so once a test sees a count, what those calls changed is in the store underneath.
    ///
    /// - Parameter operation: The operation to count.
    public func callCount(of operation: Operation) -> Int {
        faults.callCount(of: operation)
    }

    /// The contents of the file at `path`, or nil when there's no file there.
    ///
    /// - Throws: The error set for ``Operation/load``, or what the store underneath throws.
    public func load(_ path: String) throws -> Data? {
        try faults.perform(.load) { try base.load(path) }
    }

    /// Saves `data` to the file at `path`.
    ///
    /// - Throws: The error set for ``Operation/save``, or what the store underneath throws.
    public func save(_ data: Data, to path: String) throws {
        try faults.perform(.save) { try base.save(data, to: path) }
    }

    /// Removes the file or directory at `path`, with everything in it. Does nothing when there's nothing there.
    ///
    /// - Throws: The error set for ``Operation/remove``, or what the store underneath throws.
    public func remove(_ path: String) throws {
        try faults.perform(.remove) { try base.remove(path) }
    }

    /// The names of the files and directories directly inside the directory at `path`, sorted.
    ///
    /// - Throws: The error set for ``Operation/contentsOfDirectory``, or what the store underneath throws.
    public func contentsOfDirectory(at path: String) throws -> [String] {
        try faults.perform(.contentsOfDirectory) { try base.contentsOfDirectory(at: path) }
    }

    /// Removes every file and directory in the store.
    ///
    /// - Throws: The error set for ``Operation/removeAll``, or what the store underneath throws.
    public func removeAll() throws {
        try faults.perform(.removeAll) { try base.removeAll() }
    }
}
