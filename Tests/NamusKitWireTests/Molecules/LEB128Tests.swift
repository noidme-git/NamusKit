import Foundation
import Testing
@testable import NamusKitWire

struct LEB128Tests {
    @Test(arguments: [
        (UInt64(0), [0x00]), (1, [0x01]), (127, [0x7F]), (128, [0x80, 0x01]), (300, [0xAC, 0x02]),
        (624_485, [0xE5, 0x8E, 0x26]), (.max, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x01])
    ] as [(UInt64, [UInt8])])
    func encodesUnsignedValues(value: UInt64, bytes: [UInt8]) throws {
        var writer = ByteWriter()
        writer.writeLEB128(value)
        #expect(writer.data == Data(bytes))
        var reader = ByteReader(bytes)
        #expect(try reader.readLEB128(UInt64.self) == value)
        #expect(reader.isAtEnd)
    }

    @Test(arguments: [
        (Int64(0), [0x00]), (-1, [0x7F]), (63, [0x3F]), (-64, [0x40]), (64, [0xC0, 0x00]), (-65, [0xBF, 0x7F]),
        (-123_456, [0xC0, 0xBB, 0x78]),
        (.max, [0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0x00]),
        (.min, [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x7F])
    ] as [(Int64, [UInt8])])
    func encodesSignedValues(value: Int64, bytes: [UInt8]) throws {
        var writer = ByteWriter()
        writer.writeLEB128(value)
        #expect(writer.data == Data(bytes))
        var reader = ByteReader(bytes)
        #expect(try reader.readLEB128(Int64.self) == value)
        #expect(reader.isAtEnd)
    }

    /// Every value of the small types, through both directions.
    @Test func roundTripsEveryEightAndSixteenBitValue() throws {
        for value in UInt16.min...UInt16.max {
            try expectRoundTrip(value)
        }
        for value in Int16.min...Int16.max {
            try expectRoundTrip(value)
        }
        for value in UInt8.min...UInt8.max {
            try expectRoundTrip(value)
            try expectRoundTrip(Int8(bitPattern: value))
        }
    }

    @Test func roundTripsGeneratedWideValues() throws {
        var generator = SeededGenerator(seed: 0x1EB)
        for _ in 0..<2_000 {
            let shift = UInt64.random(in: 0...63, using: &generator)
            try expectRoundTrip(UInt64.random(in: .min ... .max, using: &generator) >> shift)
            try expectRoundTrip(Int64.random(in: .min ... .max, using: &generator) >> Int64(shift))
            try expectRoundTrip(UInt32.random(in: .min ... .max, using: &generator))
            try expectRoundTrip(Int32.random(in: .min ... .max, using: &generator))
        }
    }

    @Test(arguments: [
        [0x80, 0x00], [0xFF, 0x00], [0x80, 0x80, 0x00], [0xFF, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x00]
    ] as [[UInt8]])
    func refusesUnsignedEncodingsWithRedundantBytes(bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        #expect(throws: WireError.nonCanonical) { try reader.readLEB128(UInt64.self) }
        #expect(reader.offset == 0)
    }

    /// -1 is one byte (0x7F) and 1 is one byte (0x01); longer spellings only repeat the sign.
    @Test(arguments: [[0xFF, 0x7F], [0x81, 0x00], [0xC0, 0x80, 0x00], [0xBF, 0xFF, 0x7F]] as [[UInt8]])
    func refusesSignedEncodingsWithRedundantBytes(bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        #expect(throws: WireError.nonCanonical) { try reader.readLEB128(Int32.self) }
    }

    @Test func refusesValuesTooLargeForTheType() {
        var reader = ByteReader([UInt8]([0x80, 0x02]))
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(UInt8.self) }
        reader = ByteReader([UInt8]([0x80, 0x01]))
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(Int8.self) }
        reader = ByteReader([UInt8]([0x80, 0x80, 0x80, 0x80, 0x10]))
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(UInt32.self) }
        reader = ByteReader([UInt8](repeating: 0xFF, count: 9) + [0x02])
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(UInt64.self) }
        reader = ByteReader([UInt8](repeating: 0x80, count: 9) + [0x01])
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(Int64.self) }
    }

    /// A run of continuation bytes is refused once it passes the type's width, without reading on.
    @Test func refusesAVarintLongerThanTheType() {
        var reader = ByteReader([UInt8](repeating: 0x80, count: 1_000))
        #expect(throws: WireError.valueOutOfRange) { try reader.readLEB128(UInt64.self) }
        #expect(reader.offset == 0)
    }

    @Test(arguments: [[], [0x80], [0xFF, 0xFF]] as [[UInt8]])
    func refusesAVarintThatDoesntEnd(bytes: [UInt8]) {
        var reader = ByteReader(bytes)
        #expect(throws: WireError.truncated) { try reader.readLEB128(UInt64.self) }
    }

    private func expectRoundTrip<Integer: FixedWidthInteger>(
        _ value: Integer,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        var writer = ByteWriter()
        writer.writeLEB128(value)
        #expect(writer.data.count <= (Integer.bitWidth + 6) / 7, sourceLocation: sourceLocation)
        var reader = ByteReader(writer.data)
        #expect(try reader.readLEB128(Integer.self) == value, "\(value)", sourceLocation: sourceLocation)
        #expect(reader.isAtEnd, "\(value)", sourceLocation: sourceLocation)
    }
}
