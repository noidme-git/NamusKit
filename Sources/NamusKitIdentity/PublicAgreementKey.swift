import CryptoKit
import Foundation

/// A public key for key agreement, with X25519: seal messages to it and agree shared keys with it.
///
/// Share it freely. Its text form, its `Codable` form and its description are its 32 raw bytes in unpadded base64url.
///
/// Every value is safe to agree with: creating one from bytes refuses non-canonical encodings and the few points of
/// small order, whose shared secrets anyone can predict. Keys made by any honest X25519 implementation always pass.
public struct PublicAgreementKey: Sendable {
    let key: Curve25519.KeyAgreement.PublicKey

    /// Wraps a key CryptoKit derived from a private key, which needs no checks.
    init(_ key: Curve25519.KeyAgreement.PublicKey) {
        self.key = key
    }

    /// Creates a public agreement key from its 32 raw bytes.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if there aren't 32 bytes, if the encoding isn't canonical (the top bit
    ///   is set or the value isn't below the field prime), or if the point has small order.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Array($0) }
        guard Self.isSafeToAgreeWith(bytes) else { throw IdentityError.invalidKey }
        do {
            key = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: bytes)
        } catch {
            throw IdentityError.invalidKey
        }
    }

    /// Creates a public agreement key from its unpadded base64url text, the form ``base64URLEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/invalidKey`` if the text isn't canonical unpadded base64url of a valid key.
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
}

extension PublicAgreementKey {
    /// Whether `bytes` encode an X25519 public key worth agreeing with: 32 bytes, canonical, and not of small order.
    ///
    /// X25519 ignores the top bit and reduces values at or above the prime p = 2^255 - 19, so a key has several
    /// encodings unless only the canonical one is taken. Points of small order give an all-zero shared secret with
    /// every private key; with canonical encodings there are five of them (the list libsodium also refuses).
    static func isSafeToAgreeWith(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == 32, bytes[31] & 0x80 == 0, !isAtLeastFieldPrime(bytes) else { return false }
        return !smallOrderPoints.contains(bytes)
    }

    /// Whether the little-endian value with its top bit clear is at least p = 2^255 - 19: 0x7f, then thirty 0xff
    /// bytes, then a lowest byte of 0xed or more.
    private static func isAtLeastFieldPrime(_ bytes: [UInt8]) -> Bool {
        bytes[31] == 0x7F && bytes[1...30].allSatisfy { $0 == 0xFF } && bytes[0] >= 0xED
    }

    /// The canonical encodings of the points of small order: 0, 1, the two points of order 8, and p - 1.
    private static let smallOrderPoints: [[UInt8]] = [
        [UInt8](repeating: 0, count: 32),
        [0x01] + [UInt8](repeating: 0, count: 31),
        [
            0xE0, 0xEB, 0x7A, 0x7C, 0x3B, 0x41, 0xB8, 0xAE, 0x16, 0x56, 0xE3, 0xFA, 0xF1, 0x9F, 0xC4, 0x6A,
            0xDA, 0x09, 0x8D, 0xEB, 0x9C, 0x32, 0xB1, 0xFD, 0x86, 0x62, 0x05, 0x16, 0x5F, 0x49, 0xB8, 0x00
        ],
        [
            0x5F, 0x9C, 0x95, 0xBC, 0xA3, 0x50, 0x8C, 0x24, 0xB1, 0xD0, 0xB1, 0x55, 0x9C, 0x83, 0xEF, 0x5B,
            0x04, 0x44, 0x5C, 0xC4, 0x58, 0x1C, 0x8E, 0x86, 0xD8, 0x22, 0x4E, 0xDD, 0xD0, 0x9F, 0x11, 0x57
        ],
        [0xEC] + [UInt8](repeating: 0xFF, count: 30) + [0x7F]
    ]
}

extension PublicAgreementKey: Base64URLRepresentable {
    static var invalidValueError: IdentityError { .invalidKey }
}

extension PublicAgreementKey: Hashable {
    /// Whether two public agreement keys have the same raw bytes.
    public static func == (lhs: PublicAgreementKey, rhs: PublicAgreementKey) -> Bool {
        lhs.rawRepresentation == rhs.rawRepresentation
    }

    /// Hashes the key's raw bytes.
    public func hash(into hasher: inout Hasher) {
        hasher.combine(rawRepresentation)
    }
}

extension PublicAgreementKey: Codable {
    /// Decodes a public agreement key from its unpadded base64url string.
    public init(from decoder: any Decoder) throws {
        try self.init(decodingBase64URLFrom: decoder)
    }

    /// Encodes the key as its unpadded base64url string.
    public func encode(to encoder: any Encoder) throws {
        try encodeBase64URL(to: encoder)
    }
}

extension PublicAgreementKey: CustomStringConvertible {
    /// The key's unpadded base64url text.
    public var description: String {
        base64URLText
    }
}
