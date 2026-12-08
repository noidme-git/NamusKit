import Foundation

// Stand-ins for NamusKitWire's `Base64URL` and `Hex`, with the same names, signatures and strict rules, until that
// kit is on this branch. Then this file goes, and the two files that read and write text (Base64URLRepresentable
// and Fingerprint) import NamusKitWire instead.

/// Base64url (RFC 4648, section 5) without padding, decoded only in its canonical form, so each value has exactly
/// one text.
enum Base64URL {
    /// The unpadded base64url text of `bytes`.
    static func encode(_ bytes: some Sequence<UInt8>) -> String {
        Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// The bytes `text` spells, unless it has padding, characters outside the URL-safe alphabet, a length no encoder
    /// writes, or stray bits in its last character.
    static func decode(_ text: some StringProtocol) throws -> Data {
        let text = String(text)
        guard text.utf8.count % 4 != 1, text.utf8.allSatisfy(isInAlphabet) else { throw TextEncodingError() }
        var base64 = text
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        base64.append(String(repeating: "=", count: (4 - text.utf8.count % 4) % 4))
        guard let bytes = Data(base64Encoded: base64), encode(bytes) == text else { throw TextEncodingError() }
        return bytes
    }

    private static func isInAlphabet(_ character: UInt8) -> Bool {
        switch character {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"),
             UInt8(ascii: "a")...UInt8(ascii: "z"),
             UInt8(ascii: "0")...UInt8(ascii: "9"),
             UInt8(ascii: "-"), UInt8(ascii: "_"):
            true
        default:
            false
        }
    }
}

/// Hexadecimal: two digits a byte, written in lowercase unless asked otherwise, read in either case.
enum Hex {
    /// The hexadecimal digits of `bytes`.
    static func encode(_ bytes: some Sequence<UInt8>, uppercase: Bool = false) -> String {
        let digits = Array(uppercase ? "0123456789ABCDEF" : "0123456789abcdef")
        var text = ""
        for byte in bytes {
            text.append(digits[Int(byte >> 4)])
            text.append(digits[Int(byte & 0x0F)])
        }
        return text
    }

    /// The bytes `text` spells, unless it has an odd number of characters or anything but hexadecimal digits.
    static func decode(_ text: some StringProtocol) throws -> Data {
        let digits = Array(text.utf8)
        guard digits.count.isMultiple(of: 2) else { throw TextEncodingError() }
        var bytes = Data(capacity: digits.count / 2)
        for index in stride(from: 0, to: digits.count, by: 2) {
            guard let high = value(of: digits[index]), let low = value(of: digits[index + 1]) else {
                throw TextEncodingError()
            }
            bytes.append(high << 4 | low)
        }
        return bytes
    }

    private static func value(of digit: UInt8) -> UInt8? {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): digit - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}

/// What the stand-ins throw for text they don't read; callers map it to their own error, as they will NamusKitWire's.
struct TextEncodingError: Error {}
