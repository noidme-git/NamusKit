import Foundation
import NamusKitIdentity
import NamusKitWire

/// Fields written as TLV records, with LEB128 tags and lengths: what this kit sends and what it keeps in its store's
/// columns that hold more than one value. Readers skip tags they don't know, so later versions can add fields.
enum Records {
    /// The layout of every run of records.
    static let format = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)
}

/// Builds a run of records.
struct RecordWriter {
    private(set) var records: [TLVRecord] = []

    /// Adds `value` under `tag`.
    mutating func append(_ tag: UInt64, _ value: Data) {
        records.append(TLVRecord(tag: tag, value: value))
    }

    /// Adds `string`'s UTF-8 under `tag`.
    mutating func append(_ tag: UInt64, _ string: String) {
        append(tag, Data(string.utf8))
    }

    /// Adds `number` as a LEB128 varint under `tag`.
    mutating func append(_ tag: UInt64, _ number: UInt64) {
        var writer = ByteWriter()
        writer.writeLEB128(number)
        append(tag, writer.data)
    }

    /// Adds `date` as whole milliseconds since 1970 under `tag`; dates before 1970 as 1970.
    mutating func append(_ tag: UInt64, _ date: Date) {
        append(tag, UInt64(clamping: max(0, date.millisecondsSince1970)))
    }

    /// The records' bytes.
    func encoded() -> Data {
        // Records with LEB128 tags and lengths always fit their fields.
        (try? Records.format.encode(records)) ?? Data()
    }
}

/// Reads a run of records, keeping the first of each tag for single fields and every one for repeated fields.
struct RecordReader {
    private let records: [TLVRecord]

    /// Reads `bytes`.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when they don't parse as records.
    init(_ bytes: some DataProtocol) throws(MessagingError) {
        do {
            records = try Records.format.decode(bytes)
        } catch {
            throw .malformedPayload
        }
    }

    /// The first value under `tag`, or nil.
    func data(_ tag: UInt64) -> Data? {
        records.first { $0.tag == tag }?.value
    }

    /// Every value under `tag`, in order.
    func all(_ tag: UInt64) -> [Data] {
        records.filter { $0.tag == tag }.map(\.value)
    }

    /// The first value under `tag` as UTF-8 text, or nil when there's none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't UTF-8.
    func string(_ tag: UInt64) throws(MessagingError) -> String? {
        guard let bytes = data(tag) else { return nil }
        return try Self.string(bytes)
    }

    /// The first value under `tag` as a LEB128 varint, or nil when there's none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't exactly one varint.
    func number(_ tag: UInt64) throws(MessagingError) -> UInt64? {
        guard let bytes = data(tag) else { return nil }
        var reader = ByteReader(bytes)
        do {
            let number = try reader.readLEB128(UInt64.self)
            try reader.expectEnd()
            return number
        } catch {
            throw .malformedPayload
        }
    }

    /// The first value under `tag` as a date, or nil when there's none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't a number of milliseconds a date can hold.
    func date(_ tag: UInt64) throws(MessagingError) -> Date? {
        guard let milliseconds = try number(tag) else { return nil }
        guard let signed = Int64(exactly: milliseconds) else { throw .malformedPayload }
        return Date(millisecondsSince1970: signed)
    }

    /// `bytes` as UTF-8 text.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when they aren't UTF-8.
    static func string(_ bytes: Data) throws(MessagingError) -> String {
        guard let string = String(validating: bytes, as: UTF8.self) else { throw .malformedPayload }
        return string
    }
}

extension Date {
    /// Whole milliseconds since 1970, rounded down.
    var millisecondsSince1970: Int64 {
        let milliseconds = (timeIntervalSince1970 * 1000).rounded(.down)
        return Int64(exactly: milliseconds) ?? (milliseconds < 0 ? .min : .max)
    }

    /// The date `milliseconds` after 1970.
    init(millisecondsSince1970 milliseconds: Int64) {
        self.init(timeIntervalSince1970: TimeInterval(milliseconds) / 1000)
    }
}

// MARK: Values kept as records

extension Message.Attachment {
    private enum Tag {
        static let reference: UInt64 = 1
        static let contentType: UInt64 = 2
        static let byteCount: UInt64 = 3
        static let name: UInt64 = 4
    }

    /// The attachment as records.
    var encoded: Data {
        var writer = RecordWriter()
        writer.append(Tag.reference, reference)
        writer.append(Tag.contentType, contentType)
        if let byteCount, byteCount >= 0 {
            writer.append(Tag.byteCount, UInt64(byteCount))
        }
        if let name {
            writer.append(Tag.name, name)
        }
        return writer.encoded()
    }

    /// Reads an attachment from its records.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when the reference or the type is missing, or a field doesn't
    ///   parse.
    init(encoded bytes: Data) throws(MessagingError) {
        let reader = try RecordReader(bytes)
        guard let reference = try reader.string(Tag.reference), let contentType = try reader.string(Tag.contentType)
        else { throw .malformedPayload }
        let byteCount = try reader.number(Tag.byteCount).flatMap { Int(exactly: $0) }
        let name = try reader.string(Tag.name)
        self.init(reference: reference, contentType: contentType, byteCount: byteCount, name: name)
    }
}

extension Reaction {
    private enum Tag {
        static let author: UInt64 = 1
        static let emoji: UInt64 = 2
        static let date: UInt64 = 3
    }

    /// The reaction as records.
    var encoded: Data {
        var writer = RecordWriter()
        writer.append(Tag.author, author.rawRepresentation)
        writer.append(Tag.emoji, emoji)
        writer.append(Tag.date, date)
        return writer.encoded()
    }

    /// Reads a reaction from its records.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when a field is missing or doesn't parse.
    init(encoded bytes: Data) throws(MessagingError) {
        let reader = try RecordReader(bytes)
        guard let authorBytes = reader.data(Tag.author),
              let author = try? Fingerprint(rawRepresentation: authorBytes),
              let emoji = try reader.string(Tag.emoji),
              let date = try reader.date(Tag.date)
        else { throw .malformedPayload }
        self.init(author: author, emoji: emoji, date: date)
    }
}

/// Lists kept as one record per element under tag 1.
enum RecordList {
    /// The elements' encodings as one run of records.
    static func encode(_ elements: [Data]) -> Data {
        var writer = RecordWriter()
        for element in elements {
            writer.append(1, element)
        }
        return writer.encoded()
    }

    /// The elements' encodings in `bytes`.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when they don't parse.
    static func decode(_ bytes: Data) throws(MessagingError) -> [Data] {
        try RecordReader(bytes).all(1)
    }
}
