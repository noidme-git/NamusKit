import Foundation
import NamusKitWire

/// The layout both of this kit's binary formats share: a format version as a LEB128 varint, then TLV records whose
/// tags and lengths are LEB128 varints too. Readers skip tags they don't know, so a newer writer can add fields.
enum RecordLayout {
    /// The versions of the formats this kit reads and writes.
    enum Version: UInt8 {
        case first = 1
    }

    static let envelope = EnvelopeFormat<Version>(versionEncoding: .leb128)
    static let records = TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128)

    /// `records` labelled with the current version.
    static func encode(_ records: [TLVRecord]) -> Data {
        do {
            return try envelope.encode(Self.records.encode(records), version: .first)
        } catch {
            // LEB128 tags and lengths have room for any value, so encoding can't fail.
            preconditionFailure("LEB128 records failed to encode: \(error)")
        }
    }

    /// The fields in `bytes`, by tag.
    ///
    /// - Throws: ``MediaError/unsupportedVersion`` for a version this kit doesn't know, and
    ///   ``MediaError/malformedData`` when the bytes can't be read or a known tag repeats.
    static func decode(_ bytes: some DataProtocol, knownTags: Range<UInt64>) throws(MediaError) -> Fields {
        let payload: Data
        do {
            switch try envelope.decode(bytes) {
            case .known(.first, let body): payload = body
            case .unknown: throw MediaError.unsupportedVersion
            }
        } catch let error as MediaError {
            throw error
        } catch {
            throw .malformedData
        }
        let records: [TLVRecord]
        do { records = try Self.records.decode(payload) } catch { throw .malformedData }
        var values: [UInt64: Data] = [:]
        for record in records where knownTags.contains(record.tag) {
            guard values.updateValue(record.value, forKey: record.tag) == nil else { throw .malformedData }
        }
        return Fields(values: values)
    }
}

/// Writes one record's value.
struct FieldWriter {
    private(set) var records: [TLVRecord] = []

    mutating func add(_ tag: UInt64, _ value: Data) {
        records.append(TLVRecord(tag: tag, value: value))
    }

    mutating func add(_ tag: UInt64, integers: UInt64...) {
        var writer = ByteWriter()
        for integer in integers { writer.writeLEB128(integer) }
        add(tag, writer.data)
    }
}

/// The known fields read from a record run, by tag.
struct Fields {
    let values: [UInt64: Data]

    /// The bytes under `tag`, or nil when it's absent.
    func data(_ tag: UInt64) -> Data? {
        values[tag]
    }

    /// The bytes under `tag`.
    ///
    /// - Throws: ``MediaError/malformedData`` when it's absent.
    func required(_ tag: UInt64) throws(MediaError) -> Data {
        guard let value = values[tag] else { throw .malformedData }
        return value
    }

    /// The LEB128 integers under `tag`, exactly `count` of them filling the value; nil when it's absent.
    ///
    /// - Throws: ``MediaError/malformedData`` when they can't be read or bytes are left over.
    func integers(_ tag: UInt64, count: Int) throws(MediaError) -> [UInt64]? {
        guard let value = values[tag] else { return nil }
        var reader = ByteReader(value)
        do {
            var integers: [UInt64] = []
            for _ in 0..<count { integers.append(try reader.readLEB128(UInt64.self)) }
            try reader.expectEnd()
            return integers
        } catch {
            throw .malformedData
        }
    }

    /// The one LEB128 integer under `tag`, as an `Int` no larger than `maximum`.
    ///
    /// - Throws: ``MediaError/malformedData`` when it's absent, can't be read, or is too large.
    func requiredInt(_ tag: UInt64, maximum: Int = .max) throws(MediaError) -> Int {
        guard let value = try integers(tag, count: 1)?.first,
              let integer = Int(exactly: value),
              integer <= maximum else {
            throw .malformedData
        }
        return integer
    }
}
