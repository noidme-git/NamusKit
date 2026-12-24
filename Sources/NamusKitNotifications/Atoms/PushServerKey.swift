import NamusKitIdentity

/// One of a push relay's sealing keys, as an app pins it: the byte that names it, and its X25519 public half.
///
/// The ID leads every request sealed to the key, so the relay knows which of its keys opens it. An app pins its relay's
/// keys in order in a ``PushRelayConfiguration``: the first in use, the next ones for when the relay changes keys.
public struct PushServerKey: Sendable, Hashable {
    /// The byte that names the key on the wire.
    public let id: UInt8
    /// The key requests are sealed to.
    public let key: PublicAgreementKey

    /// Creates a pinned key.
    ///
    /// - Parameters:
    ///   - id: The byte that names the key, as the relay numbers its keys.
    ///   - key: The key's public half, as the relay publishes it.
    public init(id: UInt8, key: PublicAgreementKey) {
        self.id = id
        self.key = key
    }
}
