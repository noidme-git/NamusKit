import Foundation

/// A secret ``PassphraseSealing`` sealed with a passphrase: everything opening it needs except the passphrase.
///
/// It holds the strength it was sealed at, the 16-byte salt and the 24-byte nonce picked at random for it, the
/// associated data it's bound to, and the ciphertext with its 16-byte tag. None of them is secret: store or send them
/// in a format of the app's own, and make a sealed secret from them again with
/// ``init(logN:salt:nonce:associatedData:ciphertext:)``. Opening checks every part before it does any work.
public struct SealedSecret: Sendable, Hashable {
    /// The strength it was sealed at, as scrypt's cost: N = 2^`logN`.
    public let logN: UInt8

    /// The salt scrypt derived the key with.
    public let salt: Data

    /// XChaCha20-Poly1305's 24-byte nonce.
    public let nonce: Data

    /// The data the secret is bound to and carries in the clear, such as a format version or a label.
    public let associatedData: Data

    /// The sealed secret: the ciphertext, then its 16-byte tag.
    public let ciphertext: Data

    /// A sealed secret from its parts, as an app stored or received them.
    public init(logN: UInt8, salt: Data, nonce: Data, associatedData: Data, ciphertext: Data) {
        self.logN = logN
        self.salt = salt
        self.nonce = nonce
        self.associatedData = associatedData
        self.ciphertext = ciphertext
    }
}
