import Foundation
import NamusKitCore
import Synchronization

/// A secret store in memory that can act like a locked keychain or refuse writes.
final class TestSecretStore: SecretStore {
    /// What the store throws while it's locked or refusing writes.
    struct Unavailable: Error, Equatable {}

    private struct State {
        var values: [String: Data] = [:]
        var isLocked = false
        var refusesWrites = false
    }

    private let state = Mutex(State())

    func data(for key: String) throws -> Data? {
        try state.withLock { state in
            guard state.isLocked == false else { throw Unavailable() }
            return state.values[key]
        }
    }

    func set(_ data: Data?, for key: String) throws {
        try state.withLock { state in
            guard state.isLocked == false, state.refusesWrites == false else { throw Unavailable() }
            state.values[key] = data
        }
    }

    /// Whether every read and write throws, like a keychain before the device's first unlock.
    var isLocked: Bool {
        get { state.withLock { $0.isLocked } }
        set { state.withLock { $0.isLocked = newValue } }
    }

    /// Whether every write throws while reads still work.
    var refusesWrites: Bool {
        get { state.withLock { $0.refusesWrites } }
        set { state.withLock { $0.refusesWrites = newValue } }
    }

    /// Every key that holds a value, in ascending order.
    var storedKeys: [String] {
        state.withLock { $0.values.keys.sorted() }
    }
}
