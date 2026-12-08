import Foundation

/// The public half of an ``Identity``: what others need to check its signatures, seal messages to it and tell it
/// apart from other identities.
///
/// Share it freely. Its raw form is a format-version byte (1), the verifying key's 32 bytes, then the agreement key's
/// 32 bytes. Its text form, its `Codable` form and its description are that in unpadded base64url, 87 characters, for
/// links, QR codes and JSON alike.
///
/// ```swift
/// let contact = try PublicIdentity(base64URLEncoded: scannedText)
/// let isAuthentic = contact.verifyingKey.isValidSignature(signature, for: message)
/// ```
public struct PublicIdentity: Sendable, Hashable {
    /// The format version the raw form starts with.
    static let formatVersion: UInt8 = 1

    /// The length of the raw form.
    static let byteCount = 65

    /// The key that checks this identity's signatures.
    public let verifyingKey: VerifyingKey

    /// The key messages are sealed to and shared keys are agreed with.
    public let agreementKey: PublicAgreementKey

    /// Creates a public identity from its two public keys.
    public init(verifyingKey: VerifyingKey, agreementKey: PublicAgreementKey) {
        self.verifyingKey = verifyingKey
        self.agreementKey = agreementKey
    }

    /// Creates a public identity from its 65 raw bytes: the format version, the verifying key, then the agreement key.
    ///
    /// - Throws: ``IdentityError/unsupportedVersion`` if the bytes start with a format version this kit doesn't read,
    ///   and ``IdentityError/invalidKey`` if there aren't 65 bytes or either key is refused, as ``VerifyingKey`` and
    ///   ``PublicAgreementKey`` refuse encodings that aren't canonical or have small order.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Array($0) }
        guard let version = bytes.first else { throw .invalidKey }
        guard version == Self.formatVersion else { throw .unsupportedVersion }
        guard bytes.count == Self.byteCount else { throw .invalidKey }
        try self.init(
            verifyingKey: VerifyingKey(rawRepresentation: bytes[1 ..< 33]),
            agreementKey: PublicAgreementKey(rawRepresentation: bytes[33 ..< 65])
        )
    }

    /// Creates a public identity from its unpadded base64url text, the form ``base64URLEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/unsupportedVersion`` if the text holds a format version this kit doesn't read, and
    ///   ``IdentityError/invalidKey`` if it isn't canonical unpadded base64url of a valid public identity.
    public init(base64URLEncoded text: String) throws(IdentityError) {
        try self.init(base64URLText: text)
    }

    /// The 65 raw bytes: the format version, the verifying key, then the agreement key.
    public var rawRepresentation: Data {
        var bytes = Data([Self.formatVersion])
        bytes.reserveCapacity(Self.byteCount)
        bytes.append(verifyingKey.rawRepresentation)
        bytes.append(agreementKey.rawRepresentation)
        return bytes
    }

    /// The raw bytes as unpadded base64url text, 87 characters long, for links and QR codes.
    public func base64URLEncodedString() -> String {
        base64URLText
    }

    /// The fingerprint that tells this identity apart; it covers both keys.
    public var fingerprint: Fingerprint {
        Fingerprint(self)
    }
}

extension PublicIdentity: Base64URLRepresentable {
    static var invalidValueError: IdentityError { .invalidKey }
}

extension PublicIdentity: Codable {
    /// Decodes a public identity from its unpadded base64url string.
    public init(from decoder: any Decoder) throws {
        try self.init(decodingBase64URLFrom: decoder)
    }

    /// Encodes the public identity as its unpadded base64url string.
    public func encode(to encoder: any Encoder) throws {
        try encodeBase64URL(to: encoder)
    }
}

extension PublicIdentity: CustomStringConvertible {
    /// The public identity's unpadded base64url text.
    public var description: String {
        base64URLText
    }
}
