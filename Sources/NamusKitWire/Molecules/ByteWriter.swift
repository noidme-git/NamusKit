import Foundation

/// Builds binary data field by field: fixed-width integers, LEB128 varints, raw bytes, and length-prefixed bytes
/// and strings.
///
/// A write that can't be represented throws instead of truncating: a 300-byte string under a one-byte length
/// prefix is an error, never 255 bytes.
///
/// ```swift
/// var writer = ByteWriter()
/// writer.write(UInt8(1))
/// writer.write(UInt64(timestamp))
/// try writer.write(name, lengthPrefix: .uint8)
/// send(writer.data)
/// ```
public struct ByteWriter: Sendable {
    /// The bytes written so far.
    public private(set) var data: Data

    /// Creates an empty writer with room for `capacity` bytes before it grows.
    public init(capacity: Int = 0) {
        data = Data()
        data.reserveCapacity(capacity)
    }

    /// Writes `value` in its own width, big-endian unless `endianness` says otherwise: `UInt16(7)` writes two
    /// bytes. Only types of one width compile here (see ``ExactWidthInteger``), so give literals a type.
    public mutating func write<Integer: ExactWidthInteger>(_ value: Integer, endianness: Endianness = .big) {
        let ordered = endianness == .big ? value.bigEndian : value.littleEndian
        withUnsafeBytes(of: ordered) { data.append(contentsOf: $0) }
    }

    /// Writes `bytes` as they are, with nothing to say where they end.
    public mutating func write(_ bytes: some Sequence<UInt8>) {
        data.append(contentsOf: bytes)
    }

    /// Writes `value` as a LEB128 varint: unsigned LEB128 for unsigned types, signed LEB128 (as DWARF and
    /// WebAssembly use, not protobuf's zigzag) for signed ones. Always the shortest encoding.
    public mutating func writeLEB128<Integer: FixedWidthInteger>(_ value: Integer) {
        var remaining = value
        while true {
            let group = UInt8(truncatingIfNeeded: remaining) & 0x7F
            remaining >>= 7
            let isLast = Integer.isSigned
                ? (remaining == 0 && group & 0x40 == 0) || (remaining == ~Integer.zero && group & 0x40 != 0)
                : remaining == 0
            data.append(isLast ? group : group | 0x80)
            if isLast { return }
        }
    }

    /// Writes the number of bytes in `bytes`, laid out as `lengthPrefix`, then the bytes.
    ///
    /// - Throws: `WireError.lengthExceedsMaximum` when the prefix can't hold the count.
    public mutating func write(_ bytes: some Collection<UInt8>, lengthPrefix: IntegerEncoding) throws(WireError) {
        try writeLength(bytes.count, as: lengthPrefix)
        data.append(contentsOf: bytes)
    }

    /// Writes the length of `string`'s UTF-8 bytes, laid out as `lengthPrefix`, then the bytes.
    ///
    /// - Throws: `WireError.lengthExceedsMaximum` when the prefix can't hold the length.
    public mutating func write(_ string: some StringProtocol, lengthPrefix: IntegerEncoding) throws(WireError) {
        try write(string.utf8, lengthPrefix: lengthPrefix)
    }

    /// Writes `value` laid out as `encoding`; throws `valueOutOfRange` when the field is too narrow.
    mutating func writeInteger(_ value: UInt64, as encoding: IntegerEncoding) throws(WireError) {
        guard value <= encoding.maximumValue else { throw .valueOutOfRange }
        switch encoding.layout {
        case .fixed(1, _): write(UInt8(value))
        case .fixed(2, let endianness): write(UInt16(value), endianness: endianness)
        case .fixed(4, let endianness): write(UInt32(value), endianness: endianness)
        case .fixed(_, let endianness): write(value, endianness: endianness)
        case .leb128: writeLEB128(value)
        }
    }

    /// Writes a length laid out as `encoding`; throws `lengthExceedsMaximum` when the field is too narrow.
    mutating func writeLength(_ length: Int, as encoding: IntegerEncoding) throws(WireError) {
        guard length <= encoding.maximumLength else {
            throw .lengthExceedsMaximum(length: length, maximum: encoding.maximumLength)
        }
        try writeInteger(UInt64(length), as: encoding)
    }
}

// `Int` and `UInt` fail the generic `write(_:endianness:)`'s constraint. These overloads give that error a reason.
extension ByteWriter {
    /// Unavailable: an `Int` is as wide as the platform's word. Write a type of one width, such as `Int64(value)`.
    @available(*, unavailable, message: "Int's width depends on the platform; write a type of one width, like Int64")
    public mutating func write(_ value: Int, endianness: Endianness = .big) {
        fatalError("unavailable")
    }

    /// Unavailable: a `UInt` is as wide as the platform's word. Write a type of one width, such as `UInt64(value)`.
    @available(*, unavailable, message: "UInt's width depends on the platform; write a type of one width, like UInt64")
    public mutating func write(_ value: UInt, endianness: Endianness = .big) {
        fatalError("unavailable")
    }
}
