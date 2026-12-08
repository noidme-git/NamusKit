import CryptoKit
import Foundation
import NamusKitWire

/// A stable 32-byte digest that tells one public identity from another, for people to compare and apps to key by.
///
/// The fingerprint of a ``PublicIdentity`` is SHA-256 over the label `identity-fingerprint-v1`, the verifying key and
/// the agreement key. It covers both keys, so nobody can pair someone's agreement key with their own signing key and
/// keep the fingerprint. Its text form, `Codable` form and description are 64 lowercase hexadecimal digits.
///
/// ```swift
/// contact.fingerprint.formatted(.short)  // "78F2 23FE 744C E88E"
/// ```
public struct Fingerprint: Sendable, Hashable {
    static let byteCount = 32
    private static let label = Data("identity-fingerprint-v1".utf8)

    /// The fingerprint's 32 raw bytes.
    public let rawRepresentation: Data

    /// The fingerprint of `publicIdentity`.
    init(_ publicIdentity: PublicIdentity) {
        var hash = SHA256()
        hash.update(data: Self.label)
        hash.update(data: publicIdentity.verifyingKey.rawRepresentation)
        hash.update(data: publicIdentity.agreementKey.rawRepresentation)
        rawRepresentation = Data(hash.finalize())
    }

    /// Creates a fingerprint from its 32 raw bytes, for example ones kept in a binary record.
    ///
    /// - Throws: ``IdentityError/invalidFingerprint`` if there aren't 32 bytes.
    public init(rawRepresentation: some ContiguousBytes) throws(IdentityError) {
        let bytes = rawRepresentation.withUnsafeBytes { Data($0) }
        guard bytes.count == Self.byteCount else { throw IdentityError.invalidFingerprint }
        self.rawRepresentation = bytes
    }

    /// Creates a fingerprint from 64 hexadecimal digits in either case, the form ``hexEncodedString()`` gives.
    ///
    /// - Throws: ``IdentityError/invalidFingerprint`` if the text isn't 64 hexadecimal digits.
    public init(hexEncoded text: String) throws(IdentityError) {
        let bytes: Data
        do {
            bytes = try Hex.decode(text)
        } catch {
            throw IdentityError.invalidFingerprint
        }
        try self.init(rawRepresentation: bytes)
    }

    /// The fingerprint as 64 lowercase hexadecimal digits.
    public func hexEncodedString() -> String {
        Hex.encode(rawRepresentation)
    }

    /// How ``formatted(_:)`` shows a fingerprint to people.
    public enum DisplayStyle: Sendable {
        /// All 64 digits in uppercase groups of four, four groups to a line: the form to compare when checking who
        /// someone is.
        case full

        /// The first 16 digits in uppercase groups of four on one line, for lists and titles. It's too short to check
        /// who someone is.
        case short
    }

    /// The fingerprint as people read it, in groups of four uppercase hexadecimal digits.
    public func formatted(_ style: DisplayStyle = .full) -> String {
        let digits = Array(Hex.encode(rawRepresentation, uppercase: true))
        let groups = stride(from: 0, to: digits.count, by: 4).map { String(digits[$0 ..< $0 + 4]) }
        switch style {
        case .short:
            return groups.prefix(4).joined(separator: " ")
        case .full:
            return stride(from: 0, to: groups.count, by: 4)
                .map { groups[$0 ..< $0 + 4].joined(separator: " ") }
                .joined(separator: "\n")
        }
    }
}

extension Fingerprint: Comparable {
    /// Orders fingerprints by their raw bytes, so any two apps sort the same identities the same way.
    public static func < (lhs: Fingerprint, rhs: Fingerprint) -> Bool {
        lhs.rawRepresentation.lexicographicallyPrecedes(rhs.rawRepresentation)
    }
}

extension Fingerprint: Codable {
    /// Decodes a fingerprint from a string of 64 hexadecimal digits.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        do {
            try self.init(hexEncoded: text)
        } catch {
            throw DecodingError.dataCorrupted(DecodingError.Context(
                codingPath: container.codingPath,
                debugDescription: "Not 64 hexadecimal digits.",
                underlyingError: error
            ))
        }
    }

    /// Encodes the fingerprint as 64 lowercase hexadecimal digits.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(hexEncodedString())
    }
}

extension Fingerprint: CustomStringConvertible {
    /// The fingerprint as 64 lowercase hexadecimal digits.
    public var description: String {
        hexEncodedString()
    }
}
