import Foundation
import Testing
@testable import NamusKitWire

struct TLVFieldsTests {
    /// The error the tests' format throws for every way its fields fail it.
    struct Malformed: Error, Equatable {}

    typealias Fields = TLVFields<Malformed>

    private static func fields(_ records: [TLVRecord], repeats: Fields.Repeats) throws(Malformed) -> Fields {
        try Fields(records, repeats: repeats, malformed: Malformed())
    }

    private static func record(_ tag: UInt64, _ bytes: [UInt8]) -> TLVRecord {
        TLVRecord(tag: tag, value: Data(bytes))
    }

    @Test("Two values for a field read as one are the format's error under either rule, never the first or the last",
          arguments: [Fields.Repeats.never, .inListsAndSkippedTags])
    func aFieldReadAsOneValueAppearsOnce(repeats: Fields.Repeats) {
        #expect(throws: Malformed()) {
            try Self.fields([Self.record(1, [1]), Self.record(1, [2])], repeats: repeats).data(1)
        }
        #expect(throws: Malformed()) {
            try Self.fields([Self.record(1, [1]), Self.record(2, []), Self.record(1, [1])], repeats: repeats).string(1)
        }
    }

    @Test("A list repeats its tag and reads back in order; read as one value, it's the format's error")
    func listsRepeat() throws {
        let fields = try Self.fields(
            [Self.record(6, [1]), Self.record(1, [9]), Self.record(6, [2]), Self.record(6, [])],
            repeats: .inListsAndSkippedTags
        )
        #expect(fields.all(6) == [Data([1]), Data([2]), Data()])
        #expect(fields.all(7).isEmpty)
        #expect(try fields.data(1) == Data([9]))
        #expect(throws: Malformed()) { try fields.data(6) }
    }

    @Test("A tag no reader reads is skipped however often it appears, unless no tag may repeat")
    func skippedTags() throws {
        let records = [Self.record(1, [7]), Self.record(99, [1]), Self.record(99, [2])]
        #expect(try Self.fields(records, repeats: .inListsAndSkippedTags).data(1) == Data([7]))
        #expect(throws: Malformed()) { try Self.fields(records, repeats: .never) }
        #expect(try Self.fields(Array(records.dropLast()), repeats: .never).data(1) == Data([7]))
    }

    @Test("A field that's absent reads as nil, whatever its type")
    func absentFields() throws {
        let fields = try Self.fields([Self.record(1, [7])], repeats: .never)
        #expect(fields.contains(1))
        #expect(!fields.contains(2))
        #expect(try fields.data(2) == nil)
        #expect(try fields.string(2) == nil)
        #expect(try fields.varint(2) == nil)
        #expect(try fields.varints(2, count: 2) == nil)
        #expect(try fields.bigEndian(2, as: Int64.self) == nil)
    }

    @Test("Text is UTF-8 within its limit")
    func text() throws {
        let fields = try Self.fields(
            [Self.record(1, Array("née".utf8)), Self.record(2, [0xFF]), Self.record(3, Array("abcd".utf8))],
            repeats: .never
        )
        #expect(try fields.string(1) == "née")
        #expect(throws: Malformed()) { try fields.string(2) }
        #expect(try fields.string(3, maximumByteCount: 4) == "abcd")
        #expect(throws: Malformed()) { try fields.string(3, maximumByteCount: 3) }
        #expect(throws: Malformed()) { try fields.data(3, maximumByteCount: 3) }
    }

    @Test("Varints fill their field exactly, each in its shortest form")
    func varints() throws {
        let fields = try Self.fields(
            [
                Self.record(1, [0xAC, 0x02]),
                Self.record(2, [0xAC, 0x02, 0x01]),
                Self.record(3, [0x80, 0x00]),
                Self.record(4, [0x80]),
                Self.record(5, [])
            ],
            repeats: .never
        )
        #expect(try fields.varint(1) == 300)
        #expect(try fields.varints(2, count: 2) == [300, 1])
        #expect(throws: Malformed()) { try fields.varint(2) }
        #expect(throws: Malformed()) { try fields.varints(1, count: 2) }
        #expect(throws: Malformed()) { try fields.varint(3) }
        #expect(throws: Malformed()) { try fields.varint(4) }
        #expect(throws: Malformed()) { try fields.varint(5) }
    }

    @Test("A big-endian integer fills its field exactly")
    func bigEndianIntegers() throws {
        let fields = try Self.fields(
            [
                Self.record(1, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFE]),
                Self.record(2, [7]),
                Self.record(3, [0, 7])
            ],
            repeats: .never
        )
        #expect(try fields.bigEndian(1, as: Int64.self) == -2)
        #expect(try fields.bigEndian(1, as: UInt64.self) == .max - 1)
        #expect(try fields.bigEndian(2, as: UInt8.self) == 7)
        #expect(throws: Malformed()) { try fields.bigEndian(3, as: UInt8.self) }
        #expect(throws: Malformed()) { try fields.bigEndian(2, as: UInt16.self) }
    }

    @Test("What the writer writes reads back, in LEB128 tags and lengths")
    func writesWhatReadsBack() throws {
        var writer = TLVFieldWriter()
        writer.append(1, Data([0xAA]))
        writer.append(2, "née")
        writer.append(3, varints: 300, 1)
        writer.append(4, bigEndian: Int64(-2))
        writer.append(300, Data())
        writer.append(6, Data([1]))
        writer.append(6, Data([2]))

        let bytes = writer.encoded()
        #expect(bytes.prefix(3) == Data([0x01, 0x01, 0xAA]))
        #expect(try TLVFormat.leb128.decode(bytes) == writer.records)
        let fields = try Fields(decoding: bytes, repeats: .inListsAndSkippedTags, malformed: Malformed())
        #expect(try fields.data(1) == Data([0xAA]))
        #expect(try fields.string(2) == "née")
        #expect(try fields.varints(3, count: 2) == [300, 1])
        #expect(try fields.bigEndian(4, as: Int64.self) == -2)
        #expect(try fields.data(300) == Data())
        #expect(fields.all(6) == [Data([1]), Data([2])])
        #expect(TLVFieldWriter(writer.records).encoded() == bytes)
    }

    @Test("Bytes that don't parse as records are the format's error", arguments: [[0x01], [0x01, 0x02, 0xAA], [0x80]])
    func unparsedBytes(bytes: [UInt8]) {
        #expect(throws: Malformed()) {
            try Fields(decoding: Data(bytes), repeats: .inListsAndSkippedTags, malformed: Malformed())
        }
    }
}
