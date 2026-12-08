import CryptoKit
import Foundation

/// A public key that checks signatures made by its ``SigningKey``, with Ed25519.
///
/// Share it freely. Its text form, its `Codable` form and its description are its 32 raw bytes in unpadded base64url.
public struct VerifyingKey: Sendable {
    let key: Curve25519.Signing.PublicKey

    init(_ key: Curve25519.Signing.PublicKey) {
        self.key = key
    }

    /// Creates a verifying key from its 32 raw bytes.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        do {
            key = try Curve25519.Signing.PublicKey(rawRepresentation: rawRepresentation)
        } catch {
            throw IdentityError.invalidKey
        }
    }

    /// Creates a verifying key from its unpadded base64url text, the form ``base64URLEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if the text isn't canonical unpadded base64url of 32 bytes.
    public init(base64URLEncoded text: String) throws(IdentityError) {
        try self.init(base64URLText: text)
    }

    /// The key's 32 raw bytes.
    public var rawRepresentation: Data {
        key.rawRepresentation
    }

    /// The key's 32 raw bytes as unpadded base64url text.
    public func base64URLEncodedString() -> String {
        base64URLText
    }

    /// Whether `signature` is this key's signature over `message`.
    public func isValidSignature(_ signature: Signature, for message: some DataProtocol) -> Bool {
        key.isValidSignature(signature.rawRepresentation, for: message)
    }
}

extension VerifyingKey: Base64URLRepresentable {
    static var invalidValueError: IdentityError { .invalidKey }
}

extension VerifyingKey: Hashable {
    /// Whether two verifying keys have the same raw bytes.
    public static func == (lhs: VerifyingKey, rhs: VerifyingKey) -> Bool {
        lhs.rawRepresentation == rhs.rawRepresentation
    }

    /// Hashes the key's raw bytes.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawRepresentation)
    }
}

extension VerifyingKey: Codable {
    /// Decodes a verifying key from its unpadded base64url string.
    public init(from decoder: any Decoder) throws {
        try self.init(decodingBase64URLFrom: decoder)
    }

    /// Encodes the key as its unpadded base64url string.
    public func encode(to encoder: any Encoder) throws {
        try encodeBase64URL(to: encoder)
    }
}

extension VerifyingKey: CustomStringConvertible {
    /// The key's unpadded base64url text.
    public var description: String {
        base64URLText
    }
}
