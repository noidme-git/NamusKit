import Foundation

/// Reads binary data field by field, checking every read against the bytes that are left.
///
/// A read either returns its whole value and moves past it, or throws and leaves the reader where it was. Nothing
/// traps on bad input, so bytes from the network can be read directly.
///
/// ```swift
/// var reader = ByteReader(data)
/// let version = try reader.read(UInt8.self)
/// let timestamp = try reader.read(UInt64.self)
/// let name = try reader.readString(lengthPrefix: .uint8)
/// try reader.expectEnd()
/// ```
public struct ByteReader: Sendable {
    private let data: Data
    private var index: Data.Index

    /// Creates a reader positioned at the first of `bytes`.
    public init(_ bytes: some DataProtocol) {
        data = bytes as? Data ?? Data(bytes)
        index = data.startIndex
    }

    /// How many bytes have been read: the offset of the next byte.
    public var offset: Int { index - data.startIndex }

    /// How many bytes are left to read.
    public var remainingByteCount: Int { data.endIndex - index }

    /// Whether every byte has been read.
    public var isAtEnd: Bool { index == data.endIndex }

    /// Reads an integer of `type`'s width, big-endian unless `endianness` says otherwise. Only types of one width
    /// compile here (see ``ExactWidthInteger``).
    ///
    /// - Throws: `WireError.truncated` when fewer bytes are left than the type needs.
    public mutating func read<Integer: ExactWidthInteger>(
        _ type: Integer.Type,
        endianness: Endianness = .big
    ) throws(WireError) -> Integer {
        let byteCount = Integer.bitWidth / 8
        guard remainingByteCount >= byteCount else { throw .truncated }
        var magnitude = Integer.Magnitude.zero
        for position in 0..<byteCount {
            let source = endianness == .big ? position : byteCount - 1 - position
            magnitude = magnitude << 8 | Integer.Magnitude(data[index + source])
        }
        index += byteCount
        return Integer(truncatingIfNeeded: magnitude)
    }

    /// Reads the next `count` bytes.
    ///
    /// - Throws: `WireError.truncated` when fewer are left, or when `count` is negative (a length computed from bad
    ///   input).
    public mutating func readBytes(count: Int) throws(WireError) -> Data {
        guard count >= 0, count <= remainingByteCount else { throw .truncated }
        let bytes = Data(data[index..<index + count])
        index += count
        return bytes
    }

    /// Reads every byte that's left.
    public mutating func readRemainingBytes() -> Data {
        let bytes = Data(data[index...])
        index = data.endIndex
        return bytes
    }

    /// Reads a LEB128 varint into `type`: unsigned LEB128 for unsigned types, signed LEB128 for signed ones.
    ///
    /// - Throws: `WireError.truncated` when the varint doesn't end, `valueOutOfRange` when its value doesn't fit
    ///   `type`, and `nonCanonical` when it has redundant bytes.
    public mutating func readLEB128<Integer: FixedWidthInteger>(_ type: Integer.Type) throws(WireError) -> Integer {
        let maximumByteCount = (Integer.bitWidth + 6) / 7
        var result = Integer.Magnitude.zero
        var cursor = index
        for position in 0..<maximumByteCount {
            guard cursor < data.endIndex else { throw .truncated }
            let byte = data[cursor]
            cursor += 1
            let group = byte & 0x7F
            let shift = 7 * position
            if position == maximumByteCount - 1 {
                // The last byte a value of this width can use: no continuation, and nothing past the width
                // but (for signed types) copies of the sign bit.
                guard byte & 0x80 == 0 else { throw .valueOutOfRange }
                let bitsLeft = Integer.bitWidth - shift
                let beyond = group >> (bitsLeft - (Integer.isSigned ? 1 : 0))
                let fits = beyond == 0 || (Integer.isSigned && beyond == 0x7F >> (bitsLeft - 1))
                guard fits else { throw .valueOutOfRange }
            }
            result |= Integer.Magnitude(group) << shift
            guard byte & 0x80 == 0 else { continue }
            if position > 0 {
                let previous = data[cursor - 2]
                let isRedundant = Integer.isSigned
                    ? (byte == 0 && previous & 0x40 == 0) || (byte == 0x7F && previous & 0x40 != 0)
                    : byte == 0
                guard isRedundant == false else { throw .nonCanonical }
            }
            if Integer.isSigned, shift + 7 < Integer.bitWidth, group & 0x40 != 0 {
                result |= ~Integer.Magnitude.zero << (shift + 7)
            }
            index = cursor
            return Integer(truncatingIfNeeded: result)
        }
        throw .valueOutOfRange
    }

    /// Reads a length laid out as `lengthPrefix`, then that many bytes.
    ///
    /// - Throws: `WireError.truncated` when the length or the bytes run past the end, `valueOutOfRange` when the
    ///   length is too large for an `Int`, and `nonCanonical` for a LEB128 length with redundant bytes.
    public mutating func readBytes(lengthPrefix: IntegerEncoding) throws(WireError) -> Data {
        try atomically { reader throws(WireError) in
            let count = try reader.readLength(lengthPrefix)
            return try reader.readBytes(count: count)
        }
    }

    /// Reads a length laid out as `lengthPrefix`, then that many bytes of UTF-8.
    ///
    /// - Throws: `WireError.invalidUTF8` when the bytes aren't UTF-8, since invalid bytes are never replaced, or an
    ///   error from reading the length and bytes, as ``readBytes(lengthPrefix:)`` describes.
    public mutating func readString(lengthPrefix: IntegerEncoding) throws(WireError) -> String {
        try atomically { reader throws(WireError) in
            let bytes = try reader.readBytes(lengthPrefix: lengthPrefix)
            guard let string = String(validating: bytes, as: UTF8.self) else { throw .invalidUTF8 }
            return string
        }
    }

    /// Checks that every byte has been read.
    ///
    /// - Throws: `WireError.trailingBytes` with the count left over.
    public func expectEnd() throws(WireError) {
        guard isAtEnd else { throw .trailingBytes(count: remainingByteCount) }
    }

    /// Reads an unsigned integer laid out as `encoding`.
    mutating func readInteger(_ encoding: IntegerEncoding) throws(WireError) -> UInt64 {
        switch encoding.layout {
        case .fixed(1, _): UInt64(try read(UInt8.self))
        case .fixed(2, let endianness): UInt64(try read(UInt16.self, endianness: endianness))
        case .fixed(4, let endianness): UInt64(try read(UInt32.self, endianness: endianness))
        case .fixed(_, let endianness): try read(UInt64.self, endianness: endianness)
        case .leb128: try readLEB128(UInt64.self)
        }
    }

    /// Reads a length laid out as `encoding`, as an `Int`; throws `valueOutOfRange` for one too large for an `Int`.
    mutating func readLength(_ encoding: IntegerEncoding) throws(WireError) -> Int {
        try atomically { reader throws(WireError) in
            let value = try reader.readInteger(encoding)
            guard let length = Int(exactly: value) else { throw .valueOutOfRange }
            return length
        }
    }

    /// Runs `body` on a copy and keeps its progress only when it succeeds.
    private mutating func atomically<Value>(
        _ body: (inout ByteReader) throws(WireError) -> Value
    ) throws(WireError) -> Value {
        var copy = self
        let value = try body(&copy)
        self = copy
        return value
    }
}

// `Int` and `UInt` fail the generic `read(_:endianness:)`'s constraint. These overloads give that error a reason.
extension ByteReader {
    /// Unavailable: an `Int` is as wide as the platform's word. Read a type of one width, such as `Int64.self`.
    @available(*, unavailable, message: "Int's width depends on the platform; read a type of one width, like Int64")
    public mutating func read(_ type: Int.Type, endianness: Endianness = .big) throws(WireError) -> Int {
        fatalError("unavailable")
    }

    /// Unavailable: a `UInt` is as wide as the platform's word. Read a type of one width, such as `UInt64.self`.
    @available(*, unavailable, message: "UInt's width depends on the platform; read a type of one width, like UInt64")
    public mutating func read(_ type: UInt.Type, endianness: Endianness = .big) throws(WireError) -> UInt {
        fatalError("unavailable")
    }
}
