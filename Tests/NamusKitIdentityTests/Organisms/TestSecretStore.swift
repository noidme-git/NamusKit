import Foundation
import NamusKitCore
import Synchronization

/// A secret store in memory that lists every key it holds, so a test can check nothing is left behind, and can act like
/// a locked keychain, refuse writes, lose a write, or share its keys with another process.
final class TestSecretStore: SecretStore {
    /// What the store throws while it's locked or refusing writes.
    struct Unavailable: Error, Equatable {}

    private struct State {
        var values: [String: Data] = [:]
        var isLocked = false
        var refusesWrites = false
        var refusedKeys: Set<String> = []
        var forgottenWrites: Set<String> = []
        var writesFromAnotherProcess: [String: Data] = [:]
    }

    private let state = Mutex(State())

    func load(_ key: String) throws -> Data? {
        try state.withLock { state in
            guard state.isLocked == false else { throw Unavailable() }
            return state.values[key]
        }
    }

    func save(_ data: Data, to key: String) throws {
        try write(data, to: key)
    }

    func remove(_ key: String) throws {
        try write(nil, to: key)
    }

    /// Saves `data` under `key`, or removes the key's value when it's nil, unless the store refuses the write.
    private func write(_ data: Data?, to key: String) throws {
        try state.withLock { state in
            guard state.isLocked == false, state.refusesWrites == false, state.refusedKeys.contains(key) == false else {
                throw Unavailable()
            }
            state.values[key] = state.forgottenWrites.remove(key) == nil ? data : nil
            if let otherData = state.writesFromAnotherProcess.removeValue(forKey: key) {
                state.values[key] = otherData
            }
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

    /// Keys whose writes throw while every other write works, like one item a keychain won't update.
    var refusedKeys: Set<String> {
        get { state.withLock { $0.refusedKeys } }
        set { state.withLock { $0.refusedKeys = newValue } }
    }

    /// Makes the store accept the next write under `key` without throwing and keep nothing there, so the key then
    /// reads nil, like a keychain item another process removed at once.
    func forgetNextWrite(to key: String) {
        state.withLock { _ = $0.forgottenWrites.insert(key) }
    }

    /// Makes another process write `data` under `key` right after this store's next write there, as an app extension
    /// sharing the keychain could.
    func writeFromAnotherProcess(_ data: Data, afterNextWriteTo key: String) {
        state.withLock { $0.writesFromAnotherProcess[key] = data }
    }

    /// Every key that holds a value, in ascending order.
    var storedKeys: [String] {
        state.withLock { $0.values.keys.sorted() }
    }
}
