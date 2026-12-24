import CryptoKit
import Foundation
import NamusKitCore

extension ReportTicket {
    /// A ticket's number, such as R-7K2M-9QXD-4HTA, that a person quotes to the operator: worked out from the report's
    /// identifier, so the device knows it before the report is sent and the operator works out the same.
    ///
    /// It's "R-" and the first 60 bits of SHA-256 over the report identifier's UTF-8, in Crockford's base32, in three
    /// groups of four. Crockford's alphabet leaves out I, L, O and U, so text is read whatever its case, with I and L
    /// as 1 and O as 0, and hyphens anywhere after the "R" are passed over. It's coded as its text, in capitals.
    /// Pure value code: it doesn't log.
    public struct Number: TextIdentifier, RawRepresentable, Sendable, Hashable, Codable, CodingKeyRepresentable,
        CustomStringConvertible {
        /// The number's text, in capitals and in groups: R-XXXX-XXXX-XXXX.
        public let rawValue: String

        /// The number of the report with identifier `report`.
        public init(_ report: Report.ID) {
            let digest = SHA256.hash(data: Data(report.rawValue.utf8))
            let leading = digest.prefix(8).reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
            rawValue = Self.text(of: leading >> 4)
        }

        /// Reads a number from its text, as a person may type it; nil when the text isn't "R" and 12 symbols of
        /// Crockford's base32.
        public init?(rawValue: String) {
            var scalars = rawValue.unicodeScalars.makeIterator()
            guard let prefix = scalars.next(), prefix == "R" || prefix == "r" else { return nil }
            var value: UInt64 = 0
            var count = 0
            while let scalar = scalars.next() {
                if scalar == "-" { continue }
                guard count < Self.symbolCount, let symbol = Self.symbol(of: scalar) else { return nil }
                value = value << 5 | UInt64(symbol)
                count += 1
            }
            guard count == Self.symbolCount else { return nil }
            self.rawValue = Self.text(of: value)
        }

        /// How many symbols of five bits a number holds: 60 bits.
        private static let symbolCount = 12

        /// Crockford's base32 alphabet, each symbol's value its place.
        private static let alphabet = Array("0123456789ABCDEFGHJKMNPQRSTVWXYZ")

        /// The canonical text of a 60-bit `value`, the most significant symbol first.
        private static func text(of value: UInt64) -> String {
            let symbols = (0..<symbolCount).map { place in
                alphabet[Int(value >> UInt64(5 * (symbolCount - 1 - place)) & 0x1F)]
            }
            return "R-" + [0, 4, 8].map { String(symbols[$0..<$0 + 4]) }.joined(separator: "-")
        }

        /// The value of one symbol as a person may type it, any case, with I and L read as 1 and O as 0; nil for a
        /// character outside the alphabet, U among them.
        private static func symbol(of scalar: Unicode.Scalar) -> UInt8? {
            guard scalar.isASCII else { return nil }
            var byte = UInt8(scalar.value)
            if (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) { byte -= 0x20 }
            switch byte {
            case UInt8(ascii: "O"): return 0
            case UInt8(ascii: "I"), UInt8(ascii: "L"): return 1
            default: return alphabet.firstIndex(of: Character(Unicode.Scalar(byte))).map(UInt8.init)
            }
        }
    }
}
