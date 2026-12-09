import Foundation

/// Base64url (RFC 4648 §5) without padding: the URL- and filename-safe alphabet that JWTs and URL tokens use.
///
/// Decoding is strict, so every byte string has exactly one spelling: only the 64 base64url characters, no
/// padding, no whitespace, and no stray bits in the last character.
public enum Base64URL {
    private static let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)

    /// The unpadded base64url text of `bytes`.
    public static func encode(_ bytes: some Sequence<UInt8>) -> String {
        let bytes = Array(bytes)
        let length = (bytes.count * 8 + 5) / 6
        return String(unsafeUninitializedCapacity: length) { buffer in
            var written = 0
            var start = 0
            while start < bytes.count {
                let count = min(3, bytes.count - start)
                var group = UInt32(bytes[start]) << 16
                if count > 1 { group |= UInt32(bytes[start + 1]) << 8 }
                if count > 2 { group |= UInt32(bytes[start + 2]) }
                for character in 0...count {
                    buffer[written] = alphabet[Int(group >> (18 - 6 * UInt32(character)) & 0x3F)]
                    written += 1
                }
                start += 3
            }
            return written
        }
    }

    /// The bytes `text` spells.
    ///
    /// - Throws: `WireError.invalidLength` when the text is one character past a whole group of four,
    ///   `invalidCharacter` for anything outside the alphabet (padding included), and `nonCanonical` when the last
    ///   character has bits set that no encoder writes.
    public static func decode(_ text: some StringProtocol) throws(WireError) -> Data {
        let utf8 = text.utf8
        guard utf8.count % 4 != 1 else { throw .invalidLength }
        var bytes = Data(capacity: utf8.count * 3 / 4)
        var pending: UInt32 = 0
        var pendingBitCount = 0
        for (offset, character) in utf8.enumerated() {
            guard let sextet = value(of: character) else { throw .invalidCharacter(offset: offset) }
            pending = pending << 6 | UInt32(sextet)
            pendingBitCount += 6
            if pendingBitCount >= 8 {
                pendingBitCount -= 8
                bytes.append(UInt8(truncatingIfNeeded: pending >> pendingBitCount))
                pending &= (1 << pendingBitCount) - 1
            }
        }
        guard pending == 0 else { throw .nonCanonical }
        return bytes
    }

    private static func value(of character: UInt8) -> UInt8? {
        switch character {
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): character - UInt8(ascii: "A")
        case UInt8(ascii: "a")...UInt8(ascii: "z"): character - UInt8(ascii: "a") + 26
        case UInt8(ascii: "0")...UInt8(ascii: "9"): character - UInt8(ascii: "0") + 52
        case UInt8(ascii: "-"): 62
        case UInt8(ascii: "_"): 63
        default: nil
        }
    }
}
