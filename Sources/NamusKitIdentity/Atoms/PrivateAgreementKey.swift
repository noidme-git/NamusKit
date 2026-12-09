import CryptoKit
import Foundation

/// A private key for key agreement, with X25519: it opens messages sealed to its ``publicKey`` and agrees shared keys.
///
/// Keep it secret and share its ``publicKey``. Its description never shows the key.
///
/// ```swift
/// // Both sides get the same key, each from its own private key and the other's public key.
/// let key = try myKey.sharedKey(with: theirPublicKey, info: Data("chat".utf8))
/// ```
public struct PrivateAgreementKey: Sendable {
    let key: Curve25519.KeyAgreement.PrivateKey

    /// Creates a new random private agreement key.
    public init() {
        key = Curve25519.KeyAgreement.PrivateKey()
    }

    /// Creates a private agreement key from its 32 raw bytes, the form ``rawRepresentation`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        do {
            key = try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: rawRepresentation)
        } catch {
            throw IdentityError.invalidKey
        }
    }

    /// The key's 32 raw bytes. They're secret: keep them only in a secret store.
    public var rawRepresentation: Data {
        key.rawRepresentation
    }

    /// The public key others seal messages to and agree keys with.
    public var publicKey: PublicAgreementKey {
        PublicAgreementKey(key.publicKey)
    }

    /// A secret key shared with the owner of `publicKey`: X25519, then HKDF-SHA256 over its result.
    ///
    /// The other side gets the same key from its private key and this key's ``publicKey`` with the same `info` and
    /// `salt`. Use a different `info` for each purpose, so no key serves two.
    ///
    /// The key is the same in both directions and names neither side: a message sealed with it can be reflected back
    /// to its sender and still open, and nothing ties it to either side's verifying key. Between identities,
    /// ``Identity/sharedKeys(with:info:)`` gives one key per direction, bound to both identities. The key stays the
    /// same for as long as both private keys do, so it offers no forward secrecy.
    ///
    /// - Parameters:
    ///   - publicKey: The other side's public agreement key.
    ///   - info: What the key is for, such as `Data("chat".utf8)`.
    ///   - salt: An optional HKDF salt; empty by default.
    /// - Throws: ``IdentityError/invalidKey`` if the agreement gives an all-zero secret, which a valid
    ///   ``PublicAgreementKey`` never does.
    public func sharedKey(
        with publicKey: PublicAgreementKey,
        info: some DataProtocol,
        salt: some DataProtocol = Data()
    ) throws(IdentityError) -> SecretKey {
        let secret: SharedSecret
        do {
            secret = try key.sharedSecretFromKeyAgreement(with: publicKey.key)
        } catch {
            throw IdentityError.invalidKey
        }
        // RFC 7748 asks for this check. The OR of every byte runs in constant time, unlike stopping at the first
        // non-zero one.
        let isAllZero = secret.withUnsafeBytes { bytes in bytes.reduce(0, |) == 0 }
        guard !isAllZero else { throw IdentityError.invalidKey }
        return SecretKey(secret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: info,
            outputByteCount: SecretKey.byteCount
        ))
    }
}

extension PrivateAgreementKey: CustomStringConvertible, CustomReflectable {
    /// A description that leaves the key out.
    public var description: String {
        "PrivateAgreementKey(redacted)"
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the key.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
