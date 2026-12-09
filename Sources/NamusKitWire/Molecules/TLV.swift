import Foundation

/// One type-length-value record: a tag that says what the value is, and the value's bytes.
public struct TLVRecord: Sendable, Hashable {
    /// What the value is. Formats define their own tags; readers usually skip tags they don't know.
    public var tag: UInt64
    /// The value's bytes.
    public var value: Data

    /// Creates a record of `value` under `tag`.
    public init(tag: UInt64, value: Data) {
        self.tag = tag
        self.value = value
    }
}

/// How a run of TLV records is laid out: each record's tag, then its value's length, then the value.
///
/// Decoding keeps every record in order, unknown tags and repeats included, so a newer writer's fields reach the
/// app and the app decides what to skip.
///
/// ```swift
/// let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)
/// let bytes = try format.encode([TLVRecord(tag: 0, value: key)])
/// for record in try format.decode(bytes) where record.tag == 0 { … }
/// ```
public struct TLVFormat: Sendable, Hashable {
    /// How each record's tag is written.
    public let tagEncoding: IntegerEncoding
    /// How the length written before each record's value is laid out.
    public let lengthPrefix: IntegerEncoding

    /// Creates a format that writes each record's tag laid out as `tagEncoding`, then its value after a length laid
    /// out as `lengthPrefix`.
    public init(tagEncoding: IntegerEncoding, lengthPrefix: IntegerEncoding) {
        self.tagEncoding = tagEncoding
        self.lengthPrefix = lengthPrefix
    }

    /// The records, one after another.
    ///
    /// - Throws: `WireError.valueOutOfRange` when a tag doesn't fit its field, and `lengthExceedsMaximum` when a
    ///   value is too long for its length field.
    public func encode(_ records: some Sequence<TLVRecord>) throws(WireError) -> Data {
        var writer = ByteWriter()
        for record in records {
            try writer.writeInteger(record.tag, as: tagEncoding)
            try writer.write(record.value, lengthPrefix: lengthPrefix)
        }
        return writer.data
    }

    /// The records `bytes` holds, in order.
    ///
    /// - Throws: `WireError.truncated` when the last record is cut short, or the error from a tag or length that
    ///   can't be read.
    public func decode(_ bytes: some DataProtocol) throws(WireError) -> [TLVRecord] {
        var reader = ByteReader(bytes)
        var records: [TLVRecord] = []
        while reader.isAtEnd == false {
            let tag = try reader.readInteger(tagEncoding)
            let value = try reader.readBytes(lengthPrefix: lengthPrefix)
            records.append(TLVRecord(tag: tag, value: value))
        }
        return records
    }
}
