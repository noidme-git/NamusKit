import Foundation
import Testing
@testable import NamusKitWire

struct ByteWriterReaderTests {
    @Test func writesFixedWidthIntegersInEitherEndianness() {
        var writer = ByteWriter()
        writer.write(UInt16(0x0102))
        writer.write(UInt16(0x0102), endianness: .little)
        writer.write(Int32(-2))
        writer.write(UInt64(0x0102_0304_0506_0708), endianness: .little)
        writer.write(UInt8(0xFF))
        #expect(writer.data == Data([
            0x01, 0x02, 0x02, 0x01, 0xFF, 0xFF, 0xFF, 0xFE, 0x08, 0x07, 0x06, 0x05, 0x04, 0x03, 0x02, 0x01, 0xFF
        ]))
    }

    @Test func readsFixedWidthIntegersInEitherEndianness() throws {
        var reader = ByteReader(Data([0x01, 0x02, 0x02, 0x01, 0xFF, 0xFF, 0xFF, 0xFE, 0x80]))
        #expect(try reader.read(UInt16.self) == 0x0102)
        #expect(try reader.read(UInt16.self, endianness: .little) == 0x0102)
        #expect(try reader.read(Int32.self) == -2)
        #expect(try reader.read(Int8.self) == -128)
        #expect(reader.isAtEnd)
    }

    /// Every integer type of one width, the 128-bit ones included, is written in its own width and reads back.
    /// (`Int` and `UInt` don't compile here, so an untyped literal can't be written as eight bytes by mistake.)
    @Test func roundTripsEveryExactWidthType() throws {
        let wide = UInt128(0x0102_0304_0506_0708_090A_0B0C_0D0E_0F10)
        var writer = ByteWriter()
        writer.write(Int8.min)
        writer.write(UInt8.max)
        writer.write(Int16.min, endianness: .little)
        writer.write(UInt16.max)
        writer.write(Int32.min)
        writer.write(UInt32.max, endianness: .little)
        writer.write(Int64.min, endianness: .little)
        writer.write(UInt64.max)
        writer.write(Int128.min, endianness: .little)
        writer.write(wide)
        #expect(writer.data.count == 2 * (1 + 2 + 4 + 8 + 16))
        #expect(writer.data.suffix(16) == Data((1...16) as ClosedRange<UInt8>))

        var reader = ByteReader(writer.data)
        #expect(try reader.read(Int8.self) == .min)
        #expect(try reader.read(UInt8.self) == .max)
        #expect(try reader.read(Int16.self, endianness: .little) == .min)
        #expect(try reader.read(UInt16.self) == .max)
        #expect(try reader.read(Int32.self) == .min)
        #expect(try reader.read(UInt32.self, endianness: .little) == .max)
        #expect(try reader.read(Int64.self, endianness: .little) == .min)
        #expect(try reader.read(UInt64.self) == .max)
        #expect(try reader.read(Int128.self, endianness: .little) == .min)
        #expect(try reader.read(UInt128.self) == wide)
        #expect(reader.isAtEnd)
    }

    @Test func writesLengthPrefixedBytesAndStrings() throws {
        var writer = ByteWriter()
        try writer.write(Data([0xAA, 0xBB]), lengthPrefix: .uint8)
        try writer.write("é", lengthPrefix: .uint16)
        try writer.write([UInt8](), lengthPrefix: .leb128)
        try writer.write("hi", lengthPrefix: .uint32(.little))
        #expect(writer.data == Data([
            0x02, 0xAA, 0xBB, 0x00, 0x02, 0xC3, 0xA9, 0x00, 0x02, 0x00, 0x00, 0x00, 0x68, 0x69
        ]))
    }

    /// A count the prefix can't hold is an error, never a silently shortened field.
    @Test func refusesBytesTooLongForTheirPrefix() {
        var writer = ByteWriter()
        writer.write(UInt8(7))
        #expect(throws: WireError.lengthExceedsMaximum(length: 256, maximum: 255)) {
            try writer.write(Data(count: 256), lengthPrefix: .uint8)
        }
        #expect(throws: WireError.lengthExceedsMaximum(length: 65_536, maximum: 65_535)) {
            try writer.write(String(repeating: "a", count: 65_536), lengthPrefix: .uint16)
        }
        #expect(writer.data == Data([7]))
    }

    /// Writes a random sequence of fields, then reads the same sequence back.
    @Test func roundTripsGeneratedFieldSequences() throws {
        var generator = SeededGenerator(seed: 0xF1E1D)
        for index in 0..<300 {
            let fields = (0..<Int.random(in: 0...12, using: &generator)).map { _ in Field.random(using: &generator) }
            var writer = ByteWriter()
            for field in fields { try field.write(to: &writer) }
            var reader = ByteReader(writer.data)
            for field in fields {
                #expect(try field.read(from: &reader) == field, "case \(index)")
            }
            #expect(throws: Never.self, "case \(index)") { try reader.expectEnd() }
        }
    }

    /// Every field needs at least one byte, so reading any strict prefix of a message runs out of bytes.
    @Test func everyTruncationOfGeneratedMessagesThrowsTruncated() throws {
        var generator = SeededGenerator(seed: 0x7C47)
        for index in 0..<100 {
            let fields = (0..<Int.random(in: 1...6, using: &generator)).map { _ in Field.random(using: &generator) }
            var writer = ByteWriter()
            for field in fields { try field.write(to: &writer) }
            for cut in 0..<writer.data.count {
                var reader = ByteReader(writer.data.prefix(cut))
                #expect(throws: WireError.truncated, "case \(index), cut \(cut)") {
                    for field in fields { _ = try field.read(from: &reader) }
                }
            }
        }
    }

    @Test func aFailedReadLeavesTheReaderWhereItWas() throws {
        var reader = ByteReader(Data([0x01, 0x05, 0xAA, 0xBB]))
        _ = try reader.read(UInt8.self)
        #expect(throws: WireError.truncated) { try reader.readBytes(lengthPrefix: .uint8) }
        #expect(throws: WireError.truncated) { try reader.read(UInt32.self) }
        #expect(reader.offset == 1)
        #expect(try reader.read(UInt8.self) == 0x05)
    }

    @Test func refusesANegativeCount() {
        var reader = ByteReader(Data([1, 2, 3]))
        #expect(throws: WireError.truncated) { try reader.readBytes(count: -1) }
        #expect(reader.offset == 0)
    }

    @Test func refusesStringsThatArentUTF8() {
        var reader = ByteReader(Data([0x02, 0xC3, 0x28]))
        #expect(throws: WireError.invalidUTF8) { try reader.readString(lengthPrefix: .uint8) }
        #expect(reader.offset == 0)
    }

    /// A length an `Int` can't hold is out of range, and the reader stays where it was.
    @Test func refusesALengthBeyondInt() {
        var fixed = ByteReader(Data(repeating: 0xFF, count: 9))
        #expect(throws: WireError.valueOutOfRange) { try fixed.readBytes(lengthPrefix: .uint64) }
        #expect(fixed.offset == 0)
        var varint = ByteReader(Data(repeating: 0x80, count: 9) + [0x01])  // 2⁶³, one past Int.max
        #expect(throws: WireError.valueOutOfRange) { try varint.readString(lengthPrefix: .leb128) }
        #expect(varint.offset == 0)
    }

    @Test func reportsTrailingBytes() throws {
        var reader = ByteReader(Data([1, 2, 3]))
        _ = try reader.read(UInt8.self)
        #expect(throws: WireError.trailingBytes(count: 2)) { try reader.expectEnd() }
        #expect(reader.readRemainingBytes() == Data([2, 3]))
        #expect(throws: Never.self) { try reader.expectEnd() }
    }

    /// A slice of `Data` keeps its parent's indices; the reader counts from the slice's own start.
    @Test func readsADataSliceFromItsOwnStart() throws {
        let whole = Data([0xEE, 0xEE, 0x00, 0x2A, 0x01, 0x07])
        var reader = ByteReader(whole[2...])
        #expect(reader.offset == 0)
        #expect(try reader.read(UInt16.self) == 42)
        let bytes = try reader.readBytes(lengthPrefix: .uint8)
        #expect(bytes == Data([0x07]))
        #expect(bytes.startIndex == 0)
        #expect(reader.isAtEnd)
    }

    @Test func readsAnArrayOfBytes() throws {
        var reader = ByteReader([UInt8]([0x00, 0x01]))
        #expect(try reader.read(UInt16.self) == 1)
    }
}

/// One field of a generated message, with the value it holds.
private enum Field: Equatable {
    case uint8(UInt8)
    case uint16(UInt16, Endianness)
    case uint32(UInt32, Endianness)
    case int64(Int64, Endianness)
    case unsignedLEB128(UInt64)
    case signedLEB128(Int64)
    case bytes(Data, IntegerEncoding)
    case string(String, IntegerEncoding)

    static func random(using generator: inout SeededGenerator) -> Field {
        let endianness: Endianness = Bool.random(using: &generator) ? .big : .little
        let prefixes: [IntegerEncoding] = [.uint8, .uint16, .uint32(.little), .uint64, .leb128]
        let prefix = prefixes[Int.random(in: 0..<prefixes.count, using: &generator)]
        switch Int.random(in: 0..<8, using: &generator) {
        case 0: return .uint8(.random(in: .min ... .max, using: &generator))
        case 1: return .uint16(.random(in: .min ... .max, using: &generator), endianness)
        case 2: return .uint32(.random(in: .min ... .max, using: &generator), endianness)
        case 3: return .int64(.random(in: .min ... .max, using: &generator), endianness)
        case 4:
            let shift = UInt64.random(in: 0...63, using: &generator)
            return .unsignedLEB128(UInt64.random(in: .min ... .max, using: &generator) >> shift)
        case 5:
            let shift = Int64.random(in: 0...63, using: &generator)
            return .signedLEB128(Int64.random(in: .min ... .max, using: &generator) >> shift)
        case 6: return .bytes(generator.bytes(upTo: 40), prefix)
        default: return .string(generator.string(upTo: 20), prefix)
        }
    }

    func write(to writer: inout ByteWriter) throws(WireError) {
        switch self {
        case .uint8(let value): writer.write(value)
        case .uint16(let value, let endianness): writer.write(value, endianness: endianness)
        case .uint32(let value, let endianness): writer.write(value, endianness: endianness)
        case .int64(let value, let endianness): writer.write(value, endianness: endianness)
        case .unsignedLEB128(let value): writer.writeLEB128(value)
        case .signedLEB128(let value): writer.writeLEB128(value)
        case .bytes(let value, let prefix): try writer.write(value, lengthPrefix: prefix)
        case .string(let value, let prefix): try writer.write(value, lengthPrefix: prefix)
        }
    }

    func read(from reader: inout ByteReader) throws(WireError) -> Field {
        switch self {
        case .uint8: .uint8(try reader.read(UInt8.self))
        case .uint16(_, let endianness): .uint16(try reader.read(UInt16.self, endianness: endianness), endianness)
        case .uint32(_, let endianness): .uint32(try reader.read(UInt32.self, endianness: endianness), endianness)
        case .int64(_, let endianness): .int64(try reader.read(Int64.self, endianness: endianness), endianness)
        case .unsignedLEB128: .unsignedLEB128(try reader.readLEB128(UInt64.self))
        case .signedLEB128: .signedLEB128(try reader.readLEB128(Int64.self))
        case .bytes(_, let prefix): .bytes(try reader.readBytes(lengthPrefix: prefix), prefix)
        case .string(_, let prefix): .string(try reader.readString(lengthPrefix: prefix), prefix)
        }
    }
}
