import Foundation
import NamusKitIdentity
import NamusKitWire

/// Fields written as TLV records, with LEB128 tags and lengths: what this kit sends and what it keeps in its store's
/// columns that hold more than one value. NamusKitWire's ``TLVFields`` reads them by its duplicate-tag rule: a field
/// read as one value appears at most once, as two would be ambiguous; a list, such as a message's attachments, repeats
/// its tag; and tags a reader doesn't know are skipped however often they appear, so later versions can add fields
/// and lists.
typealias RecordReader = TLVFields<MessagingError>

/// Builds a run of records.
typealias RecordWriter = TLVFieldWriter

extension TLVFieldWriter {
    /// Adds `number` under `tag` as this kit writes numbers: a LEB128 varint.
    mutating func append(_ tag: UInt64, _ number: UInt64) {
        append(tag, varints: number)
    }

    /// Adds `date` under `tag` as this kit writes dates: whole milliseconds since 1970, a LEB128 varint; dates before
    /// 1970 as 1970.
    mutating func append(_ tag: UInt64, _ date: Date) {
        append(tag, UInt64(clamping: max(0, date.millisecondsSince1970)))
    }
}

extension TLVFields where Failure == MessagingError {
    /// Reads the records in `bytes`.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when they don't parse as records.
    init(_ bytes: some DataProtocol) throws(MessagingError) {
        try self.init(decoding: bytes, repeats: .inListsAndSkippedTags, malformed: .malformedPayload)
    }

    /// The number under `tag`, as this kit writes numbers, or nil when there's none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't exactly one LEB128 varint, or appears twice.
    func number(_ tag: UInt64) throws(MessagingError) -> UInt64? {
        try varint(tag)
    }

    /// The date under `tag`, as this kit writes dates, or nil when there's none.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when it isn't a number of milliseconds a date can hold.
    func date(_ tag: UInt64) throws(MessagingError) -> Date? {
        guard let milliseconds = try number(tag) else { return nil }
        guard let signed = Int64(exactly: milliseconds) else { throw .malformedPayload }
        return Date(millisecondsSince1970: signed)
    }

    /// `bytes`, one value of a list, as UTF-8 text.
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

extension Message.Part {
    private enum Tag {
        static let kind: UInt64 = 1
        static let version: UInt64 = 2
        static let payload: UInt64 = 3
    }

    /// The part as records: as an event carries it, and the store keeps it.
    var encoded: Data {
        var writer = RecordWriter()
        writer.append(Tag.kind, kind.rawValue)
        writer.append(Tag.version, UInt64(version))
        writer.append(Tag.payload, payload)
        return writer.encoded()
    }

    /// Reads a part from its records.
    ///
    /// - Throws: ``MessagingError/malformedPayload`` when a field is missing, doesn't parse, or breaks a part's limits.
    init(encoded bytes: Data) throws(MessagingError) {
        let reader = try RecordReader(bytes)
        guard let kind = try reader.string(Tag.kind).flatMap(Kind.init(rawValue:)),
              let version = try reader.number(Tag.version).flatMap({ Int(exactly: $0) }),
              let payload = try reader.data(Tag.payload),
              let part = Self(kind: kind, version: version, payload: payload)
        else { throw .malformedPayload }
        self = part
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
        guard let authorBytes = try reader.data(Tag.author),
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
