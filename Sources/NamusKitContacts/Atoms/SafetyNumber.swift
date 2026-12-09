import CryptoKit
import Foundation
import NamusKitIdentity

/// A number two people compare to check that each holds the other's real keys: 60 digits, the same on both devices.
///
/// Each of you makes it from your own public identity and the other's. The order doesn't matter, so you both see the
/// same number. Compare it side by side, or read it to each other on a call where you know the voice: if it matches,
/// nobody sits in the middle, and you can mark each other verified. If either of you gets new keys, the number changes.
///
/// ```swift
/// let number = SafetyNumber(between: identity.publicIdentity, and: contact.publicIdentity)
/// Text(number.formatted()) // "23281 36615 80360 … " — twelve groups of five
/// ```
///
/// Each identity gives 30 of the digits, from its fingerprint: SHA-512 over the label `safety-number-v1` and the
/// fingerprint, then 5,199 more rounds of SHA-512 over the previous digest and the fingerprint, so finding keys that
/// match even part of someone's digits takes far more work; the first 30 bytes, in six big-endian groups of five
/// bytes, each reduced modulo 100,000, give six groups of five digits. The two halves are ordered by fingerprint.
public struct SafetyNumber: Sendable, Hashable {
    /// The 60 digits.
    public let digits: String

    /// The label each half's hashing starts with.
    private static let label = Data("safety-number-v1".utf8)

    /// The rounds of SHA-512 each half takes.
    static let iterations = 5_200

    /// Makes the safety number of two identities. The same two give the same number in either order.
    public init(between first: PublicIdentity, and second: PublicIdentity) {
        digits = [first.fingerprint, second.fingerprint].sorted().map(Self.digits(for:)).joined()
    }

    /// The digits in twelve groups of five.
    public var groups: [String] {
        stride(from: 0, to: digits.count, by: 5).map { start in
            let lower = digits.index(digits.startIndex, offsetBy: start)
            return String(digits[lower..<digits.index(lower, offsetBy: 5)])
        }
    }

    /// The number as people read it: twelve groups of five digits on one line, separated by spaces, which is where an
    /// interface can wrap it. Three lines of four groups read well.
    public func formatted() -> String {
        groups.joined(separator: " ")
    }

    /// The 30 digits `fingerprint` gives.
    private static func digits(for fingerprint: Fingerprint) -> String {
        var hash = SHA512()
        hash.update(data: label)
        hash.update(data: fingerprint.rawRepresentation)
        var digest = Data(hash.finalize())
        for _ in 1..<iterations {
            var round = SHA512()
            round.update(data: digest)
            round.update(data: fingerprint.rawRepresentation)
            digest = Data(round.finalize())
        }
        var text = ""
        for group in 0..<6 {
            let bytes = digest[(group * 5)..<(group * 5 + 5)]
            let value = bytes.reduce(UInt64(0)) { $0 << 8 | UInt64($1) } % 100_000
            let number = String(value)
            text += String(repeating: "0", count: 5 - number.count) + number
        }
        return text
    }
}

extension SafetyNumber: CustomStringConvertible {
    /// The 60 digits.
    public var description: String {
        digits
    }
}
