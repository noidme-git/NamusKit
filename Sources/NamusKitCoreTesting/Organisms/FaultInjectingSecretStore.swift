import Foundation
import NamusKitCore

/// A secret store that fails on demand: it keeps secrets in another store, and throws the error a test chooses from
/// the operations the test chooses, as a real keychain does while the device is locked or full.
///
/// ```swift
/// let secrets = FaultInjectingSecretStore()
/// secrets.fail([.load, .save], with: CoreError.deviceLocked)          // before the first unlock
/// await #expect(throws: CoreError.deviceLocked) { try await store.loadOrCreate(named: "main") }
/// secrets.stopFailing()                                               // unlocked
/// ```
///
/// A failed operation changes nothing in the store underneath, as a failed keychain call changes nothing. Every call
/// is counted once it returns, failed ones too, so a test can check how often the code under test went to the store,
/// and once it sees a count, find what those calls saved.
public final class FaultInjectingSecretStore: SecretStore {
    /// An operation on the store.
    public enum Operation: Sendable, Hashable, CaseIterable {
        /// ``FaultInjectingSecretStore/load(_:)``.
        case load
        /// ``FaultInjectingSecretStore/save(_:to:)``.
        case save
        /// ``FaultInjectingSecretStore/remove(_:)``.
        case remove
    }

    private let base: any SecretStore
    private let faults = Faults<Operation>()

    /// Creates a store that keeps its secrets in `base` and doesn't fail until a test says so.
    ///
    /// - Parameter base: Where the secrets are kept; an empty in-memory store by default.
    public init(_ base: any SecretStore = InMemorySecretStore()) {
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

    /// The secret saved under `key`, or nil when there's none.
    ///
    /// - Throws: The error set for ``Operation/load``, or what the store underneath throws.
    public func load(_ key: String) throws -> Data? {
        try faults.perform(.load) { try base.load(key) }
    }

    /// Saves `data` under `key`, replacing what was there.
    ///
    /// - Throws: The error set for ``Operation/save``, or what the store underneath throws.
    public func save(_ data: Data, to key: String) throws {
        try faults.perform(.save) { try base.save(data, to: key) }
    }

    /// Removes the secret saved under `key`. Does nothing when there's none.
    ///
    /// - Throws: The error set for ``Operation/remove``, or what the store underneath throws.
    public func remove(_ key: String) throws {
        try faults.perform(.remove) { try base.remove(key) }
    }
}
