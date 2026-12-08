/// The 32-byte encodings of Curve25519 public keys, which both kinds of key share.
///
/// X25519 and Ed25519 keep a value modulo the field prime p = 2^255 - 19, little-endian, in the low 255 bits. X25519
/// ignores the top bit; Ed25519 keeps the sign of x there.
enum CurvePointEncoding {
    /// The length of every encoding.
    static let byteCount = 32

    /// Whether `bytes` are 32 bytes whose low 255 bits hold a value below p, its one canonical spelling. Values from p
    /// up to 2^255 - 1 spell 0 to 18 a second time.
    static func isCanonical(_ bytes: [UInt8]) -> Bool {
        guard bytes.count == byteCount else { return false }
        // p is 0x7f, then thirty 0xff bytes, then 0xed, from the most significant byte down.
        let isAtLeastFieldPrime = bytes[31] & 0x7F == 0x7F && bytes[1 ... 30].allSatisfy { $0 == 0xFF }
            && bytes[0] >= 0xED
        return !isAtLeastFieldPrime
    }

    /// `bytes` with the top bit of the last byte cleared.
    static func clearingTopBit(_ bytes: [UInt8]) -> [UInt8] {
        var bytes = bytes
        if let last = bytes.indices.last {
            bytes[last] &= 0x7F
        }
        return bytes
    }
}
