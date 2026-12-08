import Foundation
import Testing
@testable import NamusKitWire

struct Base64URLTests {
    /// RFC 4648 §10's base64 vectors, without their padding.
    @Test(arguments: [
        ("", ""), ("f", "Zg"), ("fo", "Zm8"), ("foo", "Zm9v"), ("foob", "Zm9vYg"), ("fooba", "Zm9vYmE"),
        ("foobar", "Zm9vYmFy")
    ])
    func encodesTheRFCVectors(text: String, encoded: String) throws {
        #expect(Base64URL.encode(Data(text.utf8)) == encoded)
        #expect(try Base64URL.decode(encoded) == Data(text.utf8))
    }

    @Test func usesTheURLSafeAlphabet() throws {
        #expect(Base64URL.encode([0xFB, 0xFF]) == "-_8")
        #expect(Base64URL.encode([0xFF, 0xFF, 0xFE]) == "___-")
        #expect(try Base64URL.decode("___-") == Data([0xFF, 0xFF, 0xFE]))
    }

    /// Foundation's base64, with the URL alphabet swapped in and the padding dropped, is the oracle.
    @Test func matchesFoundationsBase64OnGeneratedBytes() throws {
        var generator = SeededGenerator(seed: 0xB64)
        for index in 0..<500 {
            let bytes = generator.bytes(upTo: 96)
            let expected = bytes.base64EncodedString()
                .replacingOccurrences(of: "+", with: "-")
                .replacingOccurrences(of: "/", with: "_")
                .replacingOccurrences(of: "=", with: "")
            #expect(Base64URL.encode(bytes) == expected, "case \(index)")
            #expect(try Base64URL.decode(expected) == bytes, "case \(index)")
        }
    }

    @Test(arguments: ["Z", "Zm9vY", "Zm9vYmFyZ"])
    func refusesALengthNoEncoderWrites(text: String) {
        #expect(throws: WireError.invalidLength) { try Base64URL.decode(text) }
    }

    /// Padding, the standard alphabet's `+` and `/`, and whitespace are all outside base64url.
    @Test(arguments: [("Zg==", 2), ("Zm+v", 2), ("Zm/v", 2), (" Zg", 0), ("Zm9\n", 3), ("Zmé", 2)])
    func refusesCharactersOutsideTheAlphabet(text: String, offset: Int) {
        #expect(throws: WireError.invalidCharacter(offset: offset)) { try Base64URL.decode(text) }
    }

    /// "Zh" and "Zg" would both decode to "f" if the last character's unused bits were ignored.
    @Test(arguments: ["Zh", "Zm9", "Zm9vYh", "Zm9vYmF"])
    func refusesStrayBitsInTheLastCharacter(text: String) {
        #expect(throws: WireError.nonCanonical) { try Base64URL.decode(text) }
    }

    @Test func decodesASubstring() throws {
        let token = "Bearer Zm9v"
        #expect(try Base64URL.decode(token.dropFirst(7)) == Data("foo".utf8))
    }
}
