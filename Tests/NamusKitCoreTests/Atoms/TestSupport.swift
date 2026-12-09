import Foundation
import Synchronization
import Testing
@testable import NamusKitCore

/// The bytes 0 to 31: the salt the golden tokens below were computed with, by Python's `hmac` and `hashlib`.
let testSalt = Data(0..<32)

/// 2026-12-08T09:30:00.250Z.
let fixedDate = Date(timeIntervalSince1970: 1_796_722_200.25)

/// Counts how often something happened, from any task.
final class Counter: Sendable {
    private let count = Mutex(0)

    var value: Int {
        count.withLock { $0 }
    }

    func increment() {
        count.withLock { $0 += 1 }
    }

    /// Counts once more and returns the new count, for counting inside an expression.
    func incremented() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }
}

/// Records values in the order they arrive, from any task.
final class Recorder<Value: Sendable>: Sendable {
    private let recorded = Mutex<[Value]>([])

    var values: [Value] {
        recorded.withLock { $0 }
    }

    func record(_ value: Value) {
        recorded.withLock { $0.append(value) }
    }
}

/// Holds whoever waits on it until the test opens it.
actor Gate {
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiting.append($0) }
    }

    func open() {
        isOpen = true
        for continuation in waiting {
            continuation.resume()
        }
        waiting = []
    }
}

/// An error a test throws on purpose.
struct PlannedFailure: Error, Equatable {
    var reason = "planned"
}

/// A secret store that can be neither read nor written, as the keychain before the device's first unlock.
final class LockedSecretStore: SecretStore {
    /// How many saves were tried.
    let saves = Counter()

    func load(_ key: String) throws -> Data? {
        throw CoreError.deviceLocked
    }

    func save(_ data: Data, to key: String) throws {
        saves.increment()
        throw CoreError.deviceLocked
    }

    func remove(_ key: String) throws {
        throw CoreError.deviceLocked
    }
}

/// A secret store that reads but can't save, as a full device's keychain.
final class FullSecretStore: SecretStore {
    func load(_ key: String) throws -> Data? {
        nil
    }

    func save(_ data: Data, to key: String) throws {
        throw CoreError.outOfSpace
    }

    func remove(_ key: String) throws {}
}

/// The two file stores, so every behaviour is checked on disk and in memory alike.
enum FileStoreKind: CaseIterable, Sendable, CustomTestStringConvertible {
    case disk
    case memory

    var testDescription: String {
        switch self {
        case .disk: "on disk"
        case .memory: "in memory"
        }
    }
}

/// Runs `body` with a new, empty store of `kind`; a disk store lives in a temporary directory removed afterwards.
func withFileStore(_ kind: FileStoreKind, _ body: (any FileStore) throws -> Void) throws {
    switch kind {
    case .memory:
        try body(InMemoryFileStore())
    case .disk:
        let directory = temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        try body(DiskFileStore(directory: directory))
    }
}

/// A directory path no test has used, not created yet.
func temporaryDirectory() -> URL {
    FileManager.default.temporaryDirectory
        .appending(path: "NamusKitCoreTests-\(UUID().uuidString)", directoryHint: .isDirectory)
}
