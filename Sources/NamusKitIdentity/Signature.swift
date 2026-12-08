import Foundation

/// An Ed25519 signature: 64 bytes that a ``SigningKey`` made over a message and its ``VerifyingKey`` checks.
///
/// Its text form, its `Codable` form and its description are its raw bytes in unpadded base64url.
public struct Signature: Sendable, Hashable {
    static let byteCount = 64

    /// The signature's 64 raw bytes.
    public let rawRepresentation: Data

    /// Creates a signature from its 64 raw bytes.
    ///
    /// - Throws: ``IdentityError/invalidSignature`` if there aren't 64 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Data($0) }
        guard bytes.count == Self.byteCount else { throw IdentityError.invalidSignature }
        self.rawRepresentation = bytes
    }

    /// Creates a signature from its unpadded base64url text, the form ``base64URLEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/invalidSignature`` if the text isn't canonical unpadded base64url of 64 bytes.
    public init(base64URLEncoded text: String) throws(IdentityError) {
        try self.init(base64URLText: text)
    }

    /// The signature's 64 raw bytes as unpadded base64url text.
    public func base64URLEncodedString() -> String {
        base64URLText
    }
}

extension Signature: Base64URLRepresentable {
    static var invalidValueError: IdentityError { .invalidSignature }
}

extension Signature: Codable {
    /// Decodes a signature from its unpadded base64url string.
    public init(from decoder: any Decoder) throws {
        try self.init(decodingBase64URLFrom: decoder)
    }

    /// Encodes the signature as its unpadded base64url string.
    public func encode(to encoder: any Encoder) throws {
        try encodeBase64URL(to: encoder)
    }
}

extension Signature: CustomStringConvertible {
    /// The signature's unpadded base64url text.
    public var description: String {
        base64URLText
    }
}
