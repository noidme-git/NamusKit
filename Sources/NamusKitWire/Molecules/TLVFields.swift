import Foundation

extension TLVFormat {
    /// Tags and lengths both unsigned LEB128 varints: the layout ``TLVFields`` reads bytes in and ``TLVFieldWriter``
    /// encodes, which fits any record.
    package static let leb128 = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)
}

/// A format's fields, read by tag from a run of TLV records: bytes laid out as ``TLVFormat/leb128``, or records a
/// format with a layout of its own has decoded.
///
/// The duplicate-tag rule: two values for one field would be ambiguous, so a field read as one value appears at most
/// once, and two of them are the format's error, never the first or the last. A field read as a list, with
/// ``all(_:)``, appears any number of times. Tags a reader doesn't read are skipped, so a newer writer can add fields.
/// Whether those tags may repeat too is the format's choice, made once when it reads its fields (see ``Repeats``).
///
/// Every way the fields fail the format throws the one error it gives, its own: a value read as one that appears
/// twice, one that's too long, or one that isn't the text or number the field holds.
package struct TLVFields<Failure: Error>: Sendable {
    /// Which tags may appear more than once.
    package enum Repeats: Sendable, Hashable {
        /// No tag, whether a reader reads it or not, so readers of every version agree on which runs are valid: for
        /// signed formats, which then hold no lists of their own.
        case never
        /// The tags of lists, and the tags a reader skips: a newer writer can add a list that an older reader skips.
        case inListsAndSkippedTags
    }

    /// The error every reading failure throws: the format's own.
    package let malformed: Failure
    private let values: [UInt64: [Data]]

    /// Reads `records`.
    ///
    /// - Throws: `malformed` when a tag appears more than once and `repeats` is ``Repeats/never``.
    package init(_ records: some Sequence<TLVRecord>, repeats: Repeats, malformed: Failure) throws(Failure) {
        var values: [UInt64: [Data]] = [:]
        for record in records {
            values[record.tag, default: []].append(record.value)
            if repeats == .never, values[record.tag, default: []].count > 1 { throw malformed }
        }
        self.values = values
        self.malformed = malformed
    }

    /// Reads the records `bytes` holds.
    ///
    /// - Throws: `malformed` when they don't parse as records, or as ``init(_:repeats:malformed:)`` says.
    package init(decoding bytes: some DataProtocol, repeats: Repeats, malformed: Failure) throws(Failure) {
        let records: [TLVRecord]
        do {
            records = try TLVFormat.leb128.decode(bytes)
        } catch {
            throw malformed
        }
        try self.init(records, repeats: repeats, malformed: malformed)
    }

    /// Whether the field appears.
    package func contains(_ tag: UInt64) -> Bool {
        values[tag] != nil
    }

    /// The field's value, or nil when it's absent.
    ///
    /// - Throws: `malformed` when it appears more than once, or is longer than `maximumByteCount`.
    package func data(_ tag: UInt64, maximumByteCount: Int = .max) throws(Failure) -> Data? {
        guard let found = values[tag] else { return nil }
        guard found.count == 1, let value = found.first, value.count <= maximumByteCount else { throw malformed }
        return value
    }

    /// Every value of the list under `tag`, in the order they were written; none when it's absent.
    package func all(_ tag: UInt64) -> [Data] {
        values[tag] ?? []
    }

    /// The field's UTF-8 text, or nil when it's absent.
    ///
    /// - Throws: `malformed` when it isn't UTF-8, or as ``data(_:maximumByteCount:)`` says.
    package func string(_ tag: UInt64, maximumByteCount: Int = .max) throws(Failure) -> String? {
        guard let value = try data(tag, maximumByteCount: maximumByteCount) else { return nil }
        guard let string = String(validating: value, as: UTF8.self) else { throw malformed }
        return string
    }

    /// The field's one unsigned LEB128 varint, or nil when it's absent.
    ///
    /// - Throws: `malformed` when the value isn't exactly one varint in its shortest form.
    package func varint(_ tag: UInt64) throws(Failure) -> UInt64? {
        try varints(tag, count: 1)?.first
    }

    /// The field's `count` unsigned LEB128 varints, one after another, or nil when it's absent.
    ///
    /// - Throws: `malformed` when the value isn't exactly that many varints, each in its shortest form.
    package func varints(_ tag: UInt64, count: Int) throws(Failure) -> [UInt64]? {
        guard let value = try data(tag) else { return nil }
        var reader = ByteReader(value)
        do {
            var integers: [UInt64] = []
            integers.reserveCapacity(count)
            for _ in 0 ..< count {
                integers.append(try reader.readLEB128(UInt64.self))
            }
            try reader.expectEnd()
            return integers
        } catch {
            throw malformed
        }
    }

    /// The field's big-endian integer of `type`'s width, or nil when it's absent.
    ///
    /// - Throws: `malformed` when the value isn't exactly `type`'s width.
    package func bigEndian<Integer: ExactWidthInteger>(
        _ tag: UInt64,
        as type: Integer.Type
    ) throws(Failure) -> Integer? {
        guard let value = try data(tag) else { return nil }
        var reader = ByteReader(value)
        do {
            let integer = try reader.read(type)
            try reader.expectEnd()
            return integer
        } catch {
            throw malformed
        }
    }
}

/// Writes a format's fields as a run of TLV records, for ``TLVFields`` to read: ``encoded()`` lays them out as
/// ``TLVFormat/leb128``, and a format with a layout of its own encodes ``records``.
package struct TLVFieldWriter: Sendable {
    /// The records written so far, in order.
    package private(set) var records: [TLVRecord]

    /// Creates a writer that starts with `records`.
    package init(_ records: [TLVRecord] = []) {
        self.records = records
    }

    /// Adds `value` under `tag`. Adding a tag again makes a list.
    package mutating func append(_ tag: UInt64, _ value: Data) {
        records.append(TLVRecord(tag: tag, value: value))
    }

    /// Adds `text`'s UTF-8 under `tag`.
    package mutating func append(_ tag: UInt64, _ text: String) {
        append(tag, Data(text.utf8))
    }

    /// Adds `integers` under `tag` as unsigned LEB128 varints, one after another.
    package mutating func append(_ tag: UInt64, varints integers: UInt64...) {
        var writer = ByteWriter()
        for integer in integers {
            writer.writeLEB128(integer)
        }
        append(tag, writer.data)
    }

    /// Adds `integer` under `tag` in its own width, big-endian.
    package mutating func append<Integer: ExactWidthInteger>(_ tag: UInt64, bigEndian integer: Integer) {
        var writer = ByteWriter(capacity: Integer.bitWidth / 8)
        writer.write(integer)
        append(tag, writer.data)
    }

    /// The records' bytes.
    package func encoded() -> Data {
        do {
            return try TLVFormat.leb128.encode(records)
        } catch {
            // LEB128 tags and lengths have room for any record a Data can hold.
            preconditionFailure("TLV records with LEB128 tags and lengths always encode")
        }
    }
}
