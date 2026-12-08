/// How an unsigned integer field is laid out: one, two, four or eight bytes in either endianness, or a LEB128 varint.
///
/// Formats use it for the numbers that describe other bytes: length prefixes, TLV tags and lengths, and version
/// numbers. Fixed widths default to big-endian.
///
/// ```swift
/// try writer.write(payload, lengthPrefix: .uint16)
/// let format = TLVFormat(tagEncoding: .leb128, lengthPrefix: .uint32(.little))
/// ```
public struct IntegerEncoding: Sendable, Hashable {
    enum Layout: Sendable, Hashable {
        case fixed(byteCount: Int, endianness: Endianness)
        case leb128
    }

    let layout: Layout

    /// One byte.
    public static let uint8 = IntegerEncoding(layout: .fixed(byteCount: 1, endianness: .big))
    /// Two bytes, big-endian.
    public static let uint16 = uint16(.big)
    /// Four bytes, big-endian.
    public static let uint32 = uint32(.big)
    /// Eight bytes, big-endian.
    public static let uint64 = uint64(.big)
    /// An unsigned LEB128 varint: seven bits a byte, least significant group first, at most ten bytes.
    public static let leb128 = IntegerEncoding(layout: .leb128)

    /// Two bytes in `endianness`.
    public static func uint16(_ endianness: Endianness) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 2, endianness: endianness))
    }

    /// Four bytes in `endianness`.
    public static func uint32(_ endianness: Endianness) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 4, endianness: endianness))
    }

    /// Eight bytes in `endianness`.
    public static func uint64(_ endianness: Endianness) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 8, endianness: endianness))
    }

    /// The largest value the field can hold.
    var maximumValue: UInt64 {
        switch layout {
        case .fixed(let byteCount, _): byteCount == 8 ? .max : (1 << (8 * UInt64(byteCount))) - 1
        case .leb128: .max
        }
    }

    /// The largest length the field can hold, as an `Int`.
    var maximumLength: Int {
        Int(clamping: maximumValue)
    }
}
