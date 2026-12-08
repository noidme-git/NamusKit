import Foundation
import Testing
@testable import NamusKitWire

struct TLVTests {
    @Test func encodesTagLengthValue() throws {
        let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)
        let records = [TLVRecord(tag: 0, value: Data([0xAA])), TLVRecord(tag: 1, value: Data())]
        #expect(try format.encode(records) == Data([0x00, 0x01, 0xAA, 0x01, 0x00]))
        let wide = TLVFormat(tagEncoding: .leb128, lengthPrefix: .uint16)
        #expect(try wide.encode([TLVRecord(tag: 300, value: Data([7]))]) == Data([0xAC, 0x02, 0x00, 0x01, 0x07]))
    }

    @Test func roundTripsGeneratedRecords() throws {
        let formats = [
            TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8),
            TLVFormat(tagEncoding: .leb128, lengthPrefix: .leb128),
            TLVFormat(tagEncoding: .uint16(.little), lengthPrefix: .uint32),
            TLVFormat(tagEncoding: .uint64, lengthPrefix: .uint16)
        ]
        var generator = SeededGenerator(seed: 0x7171)
        for index in 0..<300 {
            let format = formats[index % formats.count]
            let records = (0..<Int.random(in: 0...6, using: &generator)).map { _ in
                TLVRecord(tag: UInt64.random(in: 0...255, using: &generator), value: generator.bytes(upTo: 255))
            }
            #expect(try format.decode(format.encode(records)) == records, "case \(index)")
        }
    }

    /// Unknown and repeated tags come back as written, so the app decides what to skip.
    @Test func keepsUnknownAndRepeatedTagsInOrder() throws {
        let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)
        let bytes = Data([0x09, 0x00, 0x02, 0x01, 0xAA, 0x02, 0x01, 0xBB])
        #expect(try format.decode(bytes) == [
            TLVRecord(tag: 9, value: Data()),
            TLVRecord(tag: 2, value: Data([0xAA])),
            TLVRecord(tag: 2, value: Data([0xBB]))
        ])
    }

    @Test func decodesNothingFromNoBytes() throws {
        #expect(try TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8).decode(Data()).isEmpty)
    }

    @Test(arguments: [[0x01], [0x01, 0x02, 0xAA], [0x01, 0x00, 0x02], [0x01, 0x00, 0x02, 0x00]] as [[UInt8]])
    func refusesATruncatedRecord(bytes: [UInt8]) {
        let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint16)
        #expect(throws: WireError.truncated) { try format.decode(bytes) }
    }

    @Test func refusesATagTooLargeForItsField() {
        let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)
        #expect(throws: WireError.valueOutOfRange) { try format.encode([TLVRecord(tag: 256, value: Data())]) }
    }

    @Test func refusesAValueTooLongForItsLength() {
        let format = TLVFormat(tagEncoding: .uint8, lengthPrefix: .uint8)
        #expect(throws: WireError.lengthExceedsMaximum(length: 300, maximum: 255)) {
            try format.encode([TLVRecord(tag: 1, value: Data(count: 300))])
        }
    }

    @Test func refusesANonCanonicalTag() {
        let format = TLVFormat(tagEncoding: .leb128, lengthPrefix: .uint8)
        #expect(throws: WireError.nonCanonical) { try format.decode([UInt8]([0x81, 0x00, 0x00])) }
    }
}
