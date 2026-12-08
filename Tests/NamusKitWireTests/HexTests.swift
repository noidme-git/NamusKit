import Foundation
import Testing
@testable import NamusKitWire

struct HexTests {
    /// RFC 4648 §10's base16 vectors.
    @Test(arguments: [
        ("", ""), ("f", "66"), ("fo", "666f"), ("foo", "666f6f"), ("foob", "666f6f62"),
        ("fooba", "666f6f6261"), ("foobar", "666f6f626172")
    ])
    func encodesTheRFCVectors(text: String, hex: String) throws {
        #expect(Hex.encode(Data(text.utf8)) == hex)
        #expect(try Hex.decode(hex) == Data(text.utf8))
    }

    @Test func encodesEveryByteAsFormatDoes() {
        for value in UInt8.min...UInt8.max {
            #expect(Hex.encode([value]) == String(format: "%02x", value))
            #expect(Hex.encode([value], uppercase: true) == String(format: "%02X", value))
        }
    }

    @Test func decodesEitherLetterCase() throws {
        #expect(try Hex.decode("0A1b2C") == Data([0x0A, 0x1B, 0x2C]))
    }

    @Test func roundTripsGeneratedBytes() throws {
        var generator = SeededGenerator(seed: 0x4E58)
        for index in 0..<500 {
            let bytes = generator.bytes(upTo: 64)
            #expect(try Hex.decode(Hex.encode(bytes)) == bytes, "case \(index)")
            #expect(try Hex.decode(Hex.encode(bytes, uppercase: true)) == bytes, "case \(index)")
        }
    }

    @Test func encodesASliceFromItsOwnStart() {
        let data = Data([0xAB, 0x01, 0x02])
        #expect(Hex.encode(data[1...]) == "0102")
    }

    @Test(arguments: ["0", "abc", "0a1"])
    func refusesAnOddLength(text: String) {
        #expect(throws: WireError.invalidLength) { try Hex.decode(text) }
    }

    /// Integer parsing accepts a sign, so "+f" could alias "0f"; strict decoding keeps one spelling per byte.
    @Test(arguments: [
        ("+f", 0), ("-a", 0), ("0a+b", 2), ("zz", 0), ("0x0a", 1), (" 0a ", 0), ("0a\n0", 2), ("é", 0)
    ])
    func refusesAnythingButHexDigits(text: String, offset: Int) {
        #expect(throws: WireError.invalidCharacter(offset: offset)) { try Hex.decode(text) }
    }

    @Test func decodesASubstring() throws {
        let text = "id:0a0b"
        #expect(try Hex.decode(text.dropFirst(3)) == Data([0x0A, 0x0B]))
    }
}
