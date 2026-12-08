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

    /// The fingerprint as people read it: groups of four uppercase hexadecimal digits on one line, all 64 digits
    /// unless `style` asks for fewer.
    public func formatted(_ style: FormatStyle = .full) -> String {
        style.format(self)
    }
}

extension Fingerprint {
    /// How a fingerprint shows to people: uppercase hexadecimal digits in groups of four, separated by spaces, on one
    /// line.
    ///
    /// It's a Foundation `FormatStyle`, so SwiftUI's `Text(fingerprint, format: .short)` works as well as
    /// `fingerprint.formatted(.short)`. Where the text wraps is the interface's choice; the spaces are where it can.
    public struct FormatStyle: Foundation.FormatStyle, Sendable {
        /// How much of the fingerprint a style shows.
        enum Length: Codable, Hashable, Sendable {
            case full
            case short
        }

        let length: Length

        /// The fingerprint as people read it in this style.
        public func format(_ value: Fingerprint) -> String {
            let digits = Array(Hex.encode(value.rawRepresentation, uppercase: true))
            let groupCount = length == .full ? digits.count / 4 : 4
            return stride(from: 0, to: groupCount * 4, by: 4)
                .map { String(digits[$0 ..< $0 + 4]) }
                .joined(separator: " ")
        }
    }
}

extension Foundation.FormatStyle where Self == Fingerprint.FormatStyle {
    /// All 64 digits of a fingerprint in 16 groups: the form to compare when checking who someone is.
    public static var full: Self {
        Fingerprint.FormatStyle(length: .full)
    }

    /// The first 16 digits of a fingerprint in 4 groups, for lists and titles. It's too short to check who someone
    /// is.
    public static var short: Self {
        Fingerprint.FormatStyle(length: .short)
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
