import CryptoKit
import Foundation

/// A public key that checks signatures made by its ``SigningKey``, with Ed25519.
///
/// Share it freely. Its text form, its `Codable` form and its description are its 32 raw bytes in unpadded base64url.
///
/// Every value is safe to verify with: creating one from bytes refuses non-canonical encodings and the points of
/// small order, under which one signature verifies many messages. Keys made by any honest Ed25519 implementation
/// always pass. Bytes that aren't a point on the curve at all are taken, and such a key never verifies a signature.
public struct VerifyingKey: Sendable {
    let key: Curve25519.Signing.PublicKey

    /// Wraps a key CryptoKit derived from a private key, which needs no checks.
    init(_ key: Curve25519.Signing.PublicKey) {
        self.key = key
    }

    /// Creates a verifying key from its 32 raw bytes.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 32 bytes, if the encoding isn't canonical (its low 255
    ///   bits aren't below the field prime), or if the point has small order.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Array($0) }
        guard Self.isSafeToVerifyWith(bytes) else { throw .invalidKey }
        do {
            key = try Curve25519.Signing.PublicKey(rawRepresentation: bytes)
        } catch {
            throw .invalidKey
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

extension VerifyingKey {
    /// Whether `bytes` encode an Ed25519 public key worth verifying with: 32 bytes, canonical, and not of small order.
    ///
    /// Ed25519 keeps y modulo p = 2^255 - 19 in the low 255 bits and the sign of x in the top bit. A y at or above p
    /// gives a point a second encoding. Under a point of small order one signature verifies many messages: under the
    /// identity point, the signature whose R is the identity and whose S is zero verifies every message. The
    /// small-order list is libsodium's, compared with the sign bit cleared, so each point's negation is refused too.
    ///
    /// It doesn't decompress the point: bytes that aren't on the curve pass, and CryptoKit never verifies a signature
    /// with them.
    static func isSafeToVerifyWith(_ bytes: [UInt8]) -> Bool {
        let encodedY = CurvePointEncoding.clearingTopBit(bytes)
        return CurvePointEncoding.isCanonical(encodedY) && !smallOrderEncodings.contains(encodedY)
    }

    /// The canonical encodings of y, sign bit cleared, of the points of small order: 0 (order 4), 1 (the identity,
    /// order 1), the two of order 8, and p - 1 (order 2). libsodium also lists p and p + 1, which aren't canonical.
    private static let smallOrderEncodings: [[UInt8]] = [
        [UInt8](repeating: 0, count: 32),
        [0x01] + [UInt8](repeating: 0, count: 31),
        [
            0x26, 0xE8, 0x95, 0x8F, 0xC2, 0xB2, 0x27, 0xB0, 0x45, 0xC3, 0xF4, 0x89, 0xF2, 0xEF, 0x98, 0xF0,
            0xD5, 0xDF, 0xAC, 0x05, 0xD3, 0xC6, 0x33, 0x39, 0xB1, 0x38, 0x02, 0x88, 0x6D, 0x53, 0xFC, 0x05
        ],
        [
            0xC7, 0x17, 0x6A, 0x70, 0x3D, 0x4D, 0xD8, 0x4F, 0xBA, 0x3C, 0x0B, 0x76, 0x0D, 0x10, 0x67, 0x0F,
            0x2A, 0x20, 0x53, 0xFA, 0x2C, 0x39, 0xCC, 0xC6, 0x4E, 0xC7, 0xFD, 0x77, 0x92, 0xAC, 0x03, 0x7A
        ],
        [0xEC] + [UInt8](repeating: 0xFF, count: 30) + [0x7F]
    ]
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
