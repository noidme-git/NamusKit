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
    public func load(_ key: String) -> Data? {
        secrets.withLock { $0[key] }
    }

    /// Saves `data` under `key`, replacing what was there.
    public func save(_ data: Data, to key: String) {
        secrets.withLock { $0[key] = data }
    }

    /// Removes the secret saved under `key`. Does nothing when there's none.
    public func remove(_ key: String) {
        secrets.withLock { $0[key] = nil }
    }

    /// Removes every secret.
    public func removeAll() {
        secrets.withLock { $0.removeAll() }
    }
}
