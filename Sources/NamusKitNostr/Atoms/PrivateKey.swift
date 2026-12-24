import Foundation
import NamusKitIdentity
import NamusKitWire
import P256K

/// A Nostr private key: a secp256k1 scalar that signs events with BIP-340 Schnorr signatures and opens what's
/// encrypted to its ``publicKey``.
///
/// Make a new one at random, or read one the person already has from its 32 bytes, its hex or its `nsec` form. Keep
/// it in NamusKitIdentity's `KeyRing`, in a namespace of its own, over a secret store such as NamusKitCore's keychain
/// store, never in settings or logs. Its description never shows the key.
///
/// ```swift
/// let nostrKeys = KeyRing<PrivateKey>(secrets: keychain, namespace: "nostr-keys")
/// let key = try await nostrKeys.loadOrCreate(named: "main")
/// let note = try UnsignedEvent(author: key.publicKey, kind: .textNote, content: "Hello", createdAt: .now)
///     .signed(with: key)
/// ```
public struct PrivateKey: Sendable {
    private let bytes: Data

    /// The public key others know this key by: the author of the events it signs.
    public let publicKey: PublicKey

    /// Creates a new random private key.
    public init() {
        var generator = SystemRandomNumberGenerator()
        // Almost every 32 random bytes are a valid scalar; the chance of drawing another is below 2⁻¹²⁷.
        while true {
            let candidate = Data((0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
            if let key = try? Self(rawRepresentation: candidate) {
                self = key
                return
            }
        }
    }

    /// Reads a private key from its 32 bytes.
    ///
    /// - Throws: ``NostrError/invalidKey`` if there aren't 32 bytes, or they're zero or not below the curve order.
    public init(rawRepresentation: some DataProtocol) throws(NostrError) {
        let bytes = Data(rawRepresentation)
        guard bytes.count == 32, let key = try? P256K.Schnorr.PrivateKey(dataRepresentation: bytes) else {
            throw .invalidKey
        }
        self.bytes = bytes
        publicKey = PublicKey(validatedBytes: key.xonly.dataRepresentation)
    }

    /// Reads a private key from its 64 hex digits.
    ///
    /// - Throws: ``NostrError/invalidKey`` if the text isn't 64 hex digits of a valid key.
    public init(hexEncoded text: some StringProtocol) throws(NostrError) {
        guard let bytes = try? Hex.decode(text) else { throw .invalidKey }
        try self.init(rawRepresentation: bytes)
    }

    /// The key's 32 bytes. They're secret: keep them only in a secret store.
    public var rawRepresentation: Data {
        bytes
    }

    /// A BIP-340 Schnorr signature of `message` by this key, with fresh auxiliary randomness.
    ///
    /// Events are signed for you by ``UnsignedEvent/signed(with:)``; sign other data only when a protocol defines
    /// what's signed, and hash it to 32 bytes first unless the protocol says otherwise.
    public func signature(for message: some DataProtocol) -> SchnorrSignature {
        var generator = SystemRandomNumberGenerator()
        let randomness = (0..<32).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return signature(for: message, auxiliaryRandomness: randomness)
    }

    /// A signature of `message` with the auxiliary randomness given, which tests fix to reproduce BIP-340's vectors.
    func signature(for message: some DataProtocol, auxiliaryRandomness: [UInt8]) -> SchnorrSignature {
        do {
            let key = try P256K.Schnorr.PrivateKey(dataRepresentation: bytes)
            let signature = try key.signature(customMessage: Array(message), auxiliaryRand: auxiliaryRandomness)
            return try SchnorrSignature(rawRepresentation: signature.dataRepresentation)
        } catch {
            // The key was checked when it was made, and the randomness is 32 bytes, so signing can't fail.
            preconditionFailure("Schnorr signing failed with a valid key")
        }
    }

    /// The x coordinate of the point this key and `publicKey` share (ECDH), as NIP-44 uses it.
    func sharedPoint(with publicKey: PublicKey) throws(NostrError) -> Data {
        do {
            let ours = try P256K.KeyAgreement.PrivateKey(dataRepresentation: bytes)
            // Either point with this x coordinate gives the same shared x coordinate.
            let theirs = try P256K.KeyAgreement.PublicKey(
                dataRepresentation: Data([0x02]) + publicKey.rawRepresentation,
                format: .compressed
            )
            let shared = ours.sharedSecretFromKeyAgreement(with: theirs, format: .compressed)
            // A compressed point: its parity byte, then x.
            return shared.withUnsafeBytes { Data($0.dropFirst()) }
        } catch {
            throw .invalidKey
        }
    }
}

extension PrivateKey: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// A description that leaves the key out.
    public var description: String {
        "PrivateKey(redacted)"
    }

    /// The same as ``description``: it leaves the key out.
    public var debugDescription: String {
        description
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the key.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}

extension PrivateKey: StoredKey {
    /// Format 1: the key's 32 bytes.
    public static var storedFormat: UInt8 {
        1
    }

    /// Makes a new random key, as ``init()`` does.
    public static func generate() -> PrivateKey {
        PrivateKey()
    }

    /// Opens a key from its 32 stored bytes.
    ///
    /// - Throws: `IdentityError.malformedStoredData` if they aren't 32 bytes, or they're zero or not below the curve
    ///   order.
    public init(storedBytes: Data) throws(IdentityError) {
        do {
            try self.init(rawRepresentation: storedBytes)
        } catch {
            throw .malformedStoredData
        }
    }

    /// The key's 32 bytes, the same as ``rawRepresentation``. They're secret: a ring keeps them in its secret store.
    public var storedBytes: Data {
        rawRepresentation
    }
}
