import Foundation

/// Hexadecimal (RFC 4648 base16): two digits a byte.
///
/// Decoding is strict: only hex digits, an even number of them, no prefix, sign or whitespace. Either letter case
/// decodes, as the RFC allows, so compare decoded bytes rather than strings when an identity depends on them.
public enum Hex {
    private static let lowercaseDigits = Array("0123456789abcdef".utf8)
    private static let uppercaseDigits = Array("0123456789ABCDEF".utf8)

    /// The hex digits of `bytes`, lowercase unless `uppercase` is true.
    public static func encode(_ bytes: some Sequence<UInt8>, uppercase: Bool = false) -> String {
        let digits = uppercase ? uppercaseDigits : lowercaseDigits
        let bytes = Array(bytes)
        return String(unsafeUninitializedCapacity: bytes.count * 2) { buffer in
            for (position, byte) in bytes.enumerated() {
                buffer[2 * position] = digits[Int(byte >> 4)]
                buffer[2 * position + 1] = digits[Int(byte & 0x0F)]
            }
            return bytes.count * 2
        }
    }

    /// The bytes `text` spells.
    ///
    /// - Throws: `WireError.invalidLength` for an odd number of characters, and `invalidCharacter` for anything
    ///   but `0`–`9`, `a`–`f` and `A`–`F`.
    public static func decode(_ text: some StringProtocol) throws(WireError) -> Data {
        let utf8 = text.utf8
        guard utf8.count.isMultiple(of: 2) else { throw .invalidLength }
        var bytes = Data(capacity: utf8.count / 2)
        var high: UInt8 = 0
        for (offset, character) in utf8.enumerated() {
            guard let nibble = value(of: character) else { throw .invalidCharacter(offset: offset) }
            if offset.isMultiple(of: 2) {
                high = nibble << 4
            } else {
                bytes.append(high | nibble)
            }
        }
        return bytes
    }

    /// The value of the hex digit `character`, in either case, or nil for anything else.
    static func value(of character: UInt8) -> UInt8? {
        switch character {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): character - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): character - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): character - UInt8(ascii: "A") + 10
        default: nil
        }
    }
}
