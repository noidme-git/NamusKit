/// The order of a multi-byte integer's bytes.
public enum ByteOrder: Sendable, Hashable {
    /// Most significant byte first: network byte order.
    case bigEndian
    /// Least significant byte first.
    case littleEndian
}

/// How an unsigned integer field is laid out: one, two, four or eight bytes in a byte order, or a LEB128 varint.
///
/// Formats use it for the numbers that describe other bytes: length prefixes, TLV tags and lengths, and version
/// numbers. Fixed widths default to big-endian.
///
/// ```swift
/// try writer.write(payload, lengthPrefix: .uint16)
/// let format = TLVFormat(tag: .leb128, length: .uint32(.littleEndian))
/// ```
public struct IntegerEncoding: Sendable, Hashable {
    enum Layout: Sendable, Hashable {
        case fixed(byteCount: Int, byteOrder: ByteOrder)
        case leb128
    }

    let layout: Layout

    /// One byte.
    public static let uint8 = IntegerEncoding(layout: .fixed(byteCount: 1, byteOrder: .bigEndian))
    /// Two bytes, big-endian.
    public static let uint16 = uint16(.bigEndian)
    /// Four bytes, big-endian.
    public static let uint32 = uint32(.bigEndian)
    /// Eight bytes, big-endian.
    public static let uint64 = uint64(.bigEndian)
    /// An unsigned LEB128 varint: seven bits a byte, least significant group first, at most ten bytes.
    public static let leb128 = IntegerEncoding(layout: .leb128)

    /// Two bytes in `byteOrder`.
    public static func uint16(_ byteOrder: ByteOrder) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 2, byteOrder: byteOrder))
    }

    /// Four bytes in `byteOrder`.
    public static func uint32(_ byteOrder: ByteOrder) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 4, byteOrder: byteOrder))
    }

    /// Eight bytes in `byteOrder`.
    public static func uint64(_ byteOrder: ByteOrder) -> IntegerEncoding {
        IntegerEncoding(layout: .fixed(byteCount: 8, byteOrder: byteOrder))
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
