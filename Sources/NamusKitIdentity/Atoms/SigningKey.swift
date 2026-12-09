import CryptoKit
import Foundation

/// A private key that signs messages, with Ed25519.
///
/// Keep it secret and share its ``verifyingKey``. Its description never shows the key.
///
/// ```swift
/// let signingKey = SigningKey()
/// let signature = try signingKey.signature(for: message)
/// signingKey.verifyingKey.isValidSignature(signature, for: message) // true
/// ```
public struct SigningKey: Sendable {
    let key: Curve25519.Signing.PrivateKey

    /// Creates a new random signing key.
    public init() {
        key = Curve25519.Signing.PrivateKey()
    }

    /// Creates a signing key from its 32-byte seed, the form ``rawRepresentation`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if the seed isn't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        do {
            key = try Curve25519.Signing.PrivateKey(rawRepresentation: rawRepresentation)
        } catch {
            throw IdentityError.invalidKey
        }
    }

    /// The key's 32-byte seed. It's secret: keep it only in a secret store.
    public var rawRepresentation: Data {
        key.rawRepresentation
    }

    /// The public key that checks this key's signatures.
    public var verifyingKey: VerifyingKey {
        VerifyingKey(key.publicKey)
    }

    /// Signs `message`.
    ///
    /// Signing the same message twice can give two different signatures; both verify. To keep a signature from being
    /// reused in another context, put a label for the purpose at the start of the message.
    ///
    /// - Throws: ``IdentityError/signingFailed`` if CryptoKit can't sign, which isn't expected.
    public func signature(for message: some DataProtocol) throws(IdentityError) -> Signature {
        do {
            return try Signature(rawRepresentation: key.signature(for: message))
        } catch {
            throw IdentityError.signingFailed
        }
    }
}

extension SigningKey: CustomStringConvertible, CustomReflectable {
    /// A description that leaves the key out.
    public var description: String {
        "SigningKey(redacted)"
    }

    /// A mirror without children, so `dump` and debuggers that use mirrors don't show the key.
    public var customMirror: Mirror {
        Mirror(self, children: [], displayStyle: .struct)
    }
}
