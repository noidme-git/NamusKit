import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// NIP-19's own examples and its 5,000-character limit, and a `note` checked with BIP-173's reference implementation.
struct Bech32Tests {
    static let npub = "npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg"
    static let nsec = "nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5"
    static let publicKeyHex = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
    static let privateKeyHex = "67dea2ed018072d675f5415ecfaed7d2597555e202d85b3d65ea4e58d2d92ffa"

    @Test func readsAndWritesNIP19sPublicKey() throws {
        let key = try PublicKey(npub: Self.npub)
        #expect(key.hexEncodedString() == Self.publicKeyHex)
        #expect(key.npub == Self.npub)
    }

    @Test func readsAndWritesNIP19sPrivateKey() throws {
        let key = try PrivateKey(nsec: Self.nsec)
        #expect(key.rawRepresentation == (try bytes(Self.privateKeyHex)))
        #expect(key.nsec == Self.nsec)
        #expect(key.publicKey.npub == Self.npub)
    }

    @Test func readsAndWritesANote() throws {
        let id = try Event.ID(hexEncoded: "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b")
        let note = "note1a6hkqxwn2wv43q3wvgl6srl223vsqwndn0al0yq5kq0anwc3634sd2mrmx"
        #expect(id.note == note)
        #expect(try Event.ID(note: note) == id)
    }

    @Test func readsUppercase() throws {
        #expect(try PublicKey(npub: Self.npub.uppercased()).npub == Self.npub)
    }

    @Test func refusesMixedCase() {
        let mixed = "NPUB" + Self.npub.dropFirst(4)
        #expect(throws: NostrError.invalidBech32) {
            try PublicKey(npub: mixed)
        }
    }

    @Test func refusesAChangedCharacter() {
        var characters = Array(Self.npub)
        characters[10] = characters[10] == "q" ? "p" : "q"
        #expect(throws: NostrError.invalidBech32) {
            try PublicKey(npub: String(characters))
        }
    }

    @Test func refusesTheWrongKind() {
        #expect(throws: NostrError.bech32PrefixMismatch(expected: "npub", found: "nsec")) {
            try PublicKey(npub: Self.nsec)
        }
        #expect(throws: NostrError.bech32PrefixMismatch(expected: "nsec", found: "npub")) {
            try PrivateKey(nsec: Self.npub)
        }
    }

    @Test(arguments: ["", "npub", "npub1", "npub1qqqqqq", "1qqqqqqqqq", "npub1bbbbbbbbb", "npub1 0elfcs4fr0l0r8af"])
    func refusesWhatIsntBech32(text: String) {
        #expect(throws: NostrError.self) {
            try PublicKey(npub: text)
        }
    }

    @Test func refusesValidBech32OfTheWrongLength() {
        let short = Bech32.encode(Data(repeating: 1, count: 31), prefix: "npub")
        #expect(throws: NostrError.invalidKey) {
            try PublicKey(npub: short)
        }
    }

    @Test func readsTextLongerThanBIP173sNinetyCharacters() throws {
        let data = Data((0..<200).map { UInt8(truncatingIfNeeded: $0 &* 13) })
        let text = Bech32.encode(data, prefix: "naddr")

        #expect(text.count == 332)
        #expect(try Bech32.decode(text).prefix == "naddr")
        #expect(try Bech32.decode(text).data == data)
    }

    @Test func readsUpToNIP19sFiveThousandCharactersAndRefusesLonger() throws {
        // 3,118 bytes are 4,989 characters of data: with a four-letter prefix, its separator and the checksum, 5,000.
        let data = Data(repeating: 0xA5, count: 3_118)
        let longest = Bech32.encode(data, prefix: "test")
        let overLong = Bech32.encode(data, prefix: "tests")
        #expect(longest.count == 5_000)
        #expect(overLong.count == 5_001)

        #expect(try Bech32.decode(longest, prefix: "test") == data)
        #expect(throws: NostrError.invalidBech32) {
            try Bech32.decode(overLong, prefix: "tests")
        }
        #expect(throws: NostrError.invalidBech32) {
            try Bech32.decode(overLong)
        }
    }

    @Test func refusesLongTextBeforeReadingIt() {
        #expect(throws: NostrError.invalidBech32) {
            try Bech32.decode(String(repeating: "q", count: 1_000_000))
        }
    }

    @Test func writesNIP19sTypeLengthValueRecords() throws {
        let records = [TLVRecord(tag: 0, value: Data([1, 2])), TLVRecord(tag: 1, value: Data("wss://a".utf8))]
        let bytes = try Bech32.tlv.encode(records)

        #expect(bytes == Data([0, 2, 1, 2, 1, 7]) + Data("wss://a".utf8))
        #expect(try Bech32.tlv.decode(bytes) == records)
        #expect(throws: WireError.self) {
            try Bech32.tlv.encode([TLVRecord(tag: 0, value: Data(count: 256))])
        }
    }

    @Test func roundTripsAnyBytes() throws {
        for count in [0, 1, 20, 32, 64] {
            let data = Data((0..<count).map { UInt8(truncatingIfNeeded: $0 &* 37) })
            #expect(try Bech32.decode(Bech32.encode(data, prefix: "test"), prefix: "test") == data)
        }
    }
}
