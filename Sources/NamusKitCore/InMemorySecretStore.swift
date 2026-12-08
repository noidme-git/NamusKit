import Foundation
import Synchronization

/// A secret store that keeps its secrets in memory, for tests and previews.
///
/// It behaves like ``KeychainSecretStore`` on an unlocked device, without touching the keychain, and forgets
/// everything when it's released.
public final class InMemorySecretStore: SecretStore {
    private let secrets: Mutex<[String: Data]>

    /// Creates a store holding `secrets`.
    public init(_ secrets: [String: Data] = [:]) {
        self.secrets = Mutex(secrets)
    }

    /// The secret saved under `key`, or nil when there's none.
    public func data(for key: String) -> Data? {
        secrets.withLock { $0[key] }
    }

    /// Saves `data` under `key`, or removes the key when `data` is nil.
    public func set(_ data: Data?, for key: String) {
        secrets.withLock { $0[key] = data }
    }

    /// Removes every secret.
    public func removeAll() {
        secrets.withLock { $0.removeAll() }
    }
}
