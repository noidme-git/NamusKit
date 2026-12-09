import Foundation
import NamusKitWire

/// The hex the protocol carries keys, IDs and signatures in: lowercase digits only, exactly two per byte (NIP-01).
///
/// NamusKitWire's `Hex` also reads uppercase. Here that would accept an event the rest of the network refuses, and
/// write it back with other bytes, so protocol fields are read strictly.
enum LowercaseHex {
    /// The `byteCount` bytes `text` spells in lowercase hex, or `nil` when it spells anything else.
    static func decode(_ text: some StringProtocol, byteCount: Int) -> Data? {
        let digits = text.utf8
        guard digits.count == byteCount * 2,
              digits.allSatisfy({ (0x30...0x39).contains($0) || (0x61...0x66).contains($0) }) else {
            return nil
        }
        return try? Hex.decode(text)
    }
}
