import Foundation
@testable import NamusKitNostr
import NamusKitWire
import Testing

/// Share links (NIP-19): NIP-19's published examples, and `nevent` and `naddr` texts written and read by nostr-tools
/// 2.26.1, an independent implementation. This kit writes a link's records in the order of their types, as NIP-19's
/// `nprofile` example does; nostr-tools writes them the other way round, and each reads the other's.
struct NostrEntityTests {
    /// NIP-19's sample public key, and the event ID ``Bech32Tests`` checks with BIP-173's reference implementation.
    static let author = "7e7e9c42a91bfef19fa929e5fda1b72e0ebc1a4c1141673e2794234d86addf4e"
    static let eventID = "eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"
    static let relay = URL(string: "wss://relay.example.com")!

    // MARK: NIP-19's examples

    @Test func readsAndWritesNIP19sProfileExample() throws {
        let text = "nprofile1qqsrhuxx8l9ex335q7he0f09aej04zpazpl0ne2cgukyawd24mayt8gpp4mhxue69uhhytnc9e3k7mgpz4mhxue"
            + "69uhkg6nzv9ejuumpv34kytnrdaksjlyr9p"
        let key = try PublicKey(hexEncoded: "3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d")
        let profile = NostrEntity.profile(
            key, relays: [URL(string: "wss://r.x.com")!, URL(string: "wss://djbas.sadkb.com")!]
        )

        #expect(try NostrEntity(bech32: text) == profile)
        #expect(try profile.bech32 == text)
    }

    @Test(arguments: [
        ("npub10elfcs4fr0l0r8af98jlmgdh9c8tcxjvz9qkw038js35mp4dma8qzvjptg", author),
        ("npub180cvv07tjdrrgpa0j7j7tmnyl2yr6yr7l8j4s3evf6u64th6gkwsyjh6w6",
         "3bf0c63fcb93463407af97a5e5ee64fa883d107ef9e558472c4eb9aaaefa459d")
    ])
    func readsNIP19sPublicKeysAsProfilesWithoutRelays(npub: String, hex: String) throws {
        #expect(try NostrEntity(bech32: npub) == .profile(PublicKey(hexEncoded: hex)))
    }

    @Test func readsANoteAsAnEventWithoutHints() throws {
        let note = "note1a6hkqxwn2wv43q3wvgl6srl223vsqwndn0al0yq5kq0anwc3634sd2mrmx"
        #expect(try NostrEntity(bech32: note) == .event(Event.ID(hexEncoded: Self.eventID)))
    }

    @Test func refusesAKeyOrAnIDOfTheWrongLength() {
        #expect(throws: NostrError.invalidKey) {
            try NostrEntity(bech32: Bech32.encode(Data(repeating: 1, count: 31), prefix: "npub"))
        }
        #expect(throws: NostrError.invalidEventID) {
            try NostrEntity(bech32: Bech32.encode(Data(repeating: 1, count: 31), prefix: "note"))
        }
    }

    @Test func refusesNIP19sPrivateKey() {
        #expect(throws: NostrError.unsupportedEntity(prefix: "nsec")) {
            try NostrEntity(bech32: "nsec1vl029mgpspedva04g90vltkh6fvh240zqtv9k0t9af8935ke9laqsnlfe5")
        }
    }

    // MARK: Events and addresses, with nostr-tools

    @Test func readsAndWritesAnEventWithItsHints() throws {
        let event = NostrEntity.event(
            try Event.ID(hexEncoded: Self.eventID),
            relays: [Self.relay],
            author: try PublicKey(hexEncoded: Self.author),
            kind: .textNote
        )
        let ours = "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6cpzamhxue69uhhyetvv9ujuetcv9khqmr99"
            + "e3k7mgzypl8a8zz4ydlauvl4y57tldpkuhqa0q6fsg5zee7y72zxnvx4h05uqcyqqqqqqgclczvm"
        let theirs = "nevent1qvzqqqqqqypzqln7n3p2jxl77x06j209lksmwtswhsdycy2pvulz09prfkr2mh6wqythwumn8ghj7un9d3shjtn90"
            + "psk6urvv5hxxmmdqqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6czlkpz6"

        #expect(try event.bech32 == ours)
        #expect(try NostrEntity(bech32: ours) == event)
        #expect(try NostrEntity(bech32: theirs) == event)
    }

    @Test func readsAndWritesAnEventWithNoHints() throws {
        let event = NostrEntity.event(try Event.ID(hexEncoded: Self.eventID))
        let text = "nevent1qqswatmqr8f48x2csghxy0agpl49gkgq8fkeh7lhjq2tq87ehvgag6crqnthz"

        #expect(try event.bech32 == text)
        #expect(try NostrEntity(bech32: text) == event)
    }

    @Test func readsAndWritesAnAddressableEventsAddress() throws {
        let address = try #require(Event.Address(tagValue: "30402:\(Self.author):bike-2026"))
        let entity = NostrEntity.address(address, relays: [Self.relay])
        let ours = "naddr1qqyky6ttv5knyvpjxcq3wamnwvaz7tmjv4kxz7fwv4uxzmtsd3jjucm0d5pzqln7n3p2jxl77x06j209lksmwtswhs"
            + "dycy2pvulz09prfkr2mh6wqvzqqqrkcgmq8d5n"
        let theirs = "naddr1qvzqqqrkcgpzqln7n3p2jxl77x06j209lksmwtswhsdycy2pvulz09prfkr2mh6wqythwumn8ghj7un9d3shjtn90p"
            + "sk6urvv5hxxmmdqqyky6ttv5knyvpjxc56mzlx"

        #expect(try entity.bech32 == ours)
        #expect(try NostrEntity(bech32: ours) == entity)
        #expect(try NostrEntity(bech32: theirs) == entity)
    }

    @Test func readsAndWritesAReplaceableEventsAddressWithItsEmptyIdentifier() throws {
        let address = try #require(Event.Address(tagValue: "10003:\(Self.author):"))
        let text = "naddr1qqqqygr706wy92gmlmcel2ffuh76rdewp67p5nq3g9nnufu5ydxcdtwlfcpsgqqqyufsjultfp"

        #expect(try NostrEntity.address(address).bech32 == text)
        #expect(try NostrEntity(bech32: text) == .address(address))
    }

    @Test func writesAProfileWithoutRelaysAsAnNprofile() throws {
        let key = try PublicKey(hexEncoded: Self.author)
        let text = "nprofile1qqs8ul5ug253hlh3n75jne0a5xmjur4urfxpzst88cnegg6ds6ka7nsz6vqwn"

        #expect(try NostrEntity.profile(key).bech32 == text)
        #expect(try NostrEntity(bech32: text) == .profile(key))
    }

    // MARK: What NIP-19 asks readers to forgive, and what they mustn't

    @Test func skipsRecordsOfTypesNIP19DoesntDefine() throws {
        // Types 9 and 200, before and after the known ones.
        let text = "nprofile1pyzkcct5v4eqqgr706wy92gmlmcel2ffuh76rdewp67p5nq3g9nnufu5ydxcdtwlfcq3wamnwvaz7tmjv4kxz7f"
            + "wv4uxzmtsd3jjucm0dhyzpm40vqvax5uetzpzuc3l4q8754zeqqaxmxlm77gpfvqlmxa3r4rtuspkrn"
        let profile = NostrEntity.profile(try PublicKey(hexEncoded: Self.author), relays: [Self.relay])
        #expect(try NostrEntity(bech32: text) == profile)
    }

    @Test func skipsTheRecordsAProfileDoesntHoldHoweverOftenTheyAppear() throws {
        // NIP-19 gives an author (type 2) and a kind (3) only to events and addresses.
        let key = try PublicKey(hexEncoded: Self.author)
        let records = [
            TLVRecord(tag: 0, value: key.rawRepresentation),
            TLVRecord(tag: 2, value: key.rawRepresentation),
            TLVRecord(tag: 3, value: MalformedLink.kind(1)),
            TLVRecord(tag: 2, value: key.rawRepresentation),
            TLVRecord(tag: 3, value: MalformedLink.kind(7))
        ]
        let text = Bech32.encode(try Bech32.tlv.encode(records), prefix: "nprofile")

        #expect(try NostrEntity(bech32: text) == .profile(key))
    }

    @Test func keepsOnlyWebSocketRelayHints() throws {
        // https://relay.example.com, wss://relay.example.com, "not a relay", ws://relay.example.org:7777/path, wss://
        let text = "nprofile1qqs8ul5ug253hlh3n75jne0a5xmjur4urfxpzst88cnegg6ds6ka7nspr958garswvaz7tmjv4kxz7fwv4uxzmt"
            + "sd3jjucm0d5q3wamnwvaz7tmjv4kxz7fwv4uxzmtsd3jjucm0d5qskmn0wssxzgrjv4kxz7gpypmhxw309aex2mrp0yhx27r"
            + "pd4cxcefwdaexww3hxumnwtmsv96xsqgxwaehxw309uwdm3ud"
        let relays = [Self.relay, URL(string: "ws://relay.example.org:7777/path")!]
        let profile = NostrEntity.profile(try PublicKey(hexEncoded: Self.author), relays: relays)
        #expect(try NostrEntity(bech32: text) == profile)
    }

    @Test func writesOnlyWebSocketRelayHints() throws {
        let key = try PublicKey(hexEncoded: Self.author)
        let long = URL(string: "wss://relay.example.com/" + String(repeating: "a", count: 232))!
        let hints = [URL(string: "https://relay.example.com")!, Self.relay, long, URL(string: "file:///relay")!]

        let text = try NostrEntity.profile(key, relays: hints).bech32
        #expect(try NostrEntity(bech32: text) == .profile(key, relays: [Self.relay]))
    }

    @Test func leavesOutTheHintsThatWouldTakeTheTextPastItsLimit() throws {
        let key = try PublicKey(hexEncoded: Self.author)
        let hints = (0..<200).map { URL(string: "wss://relay\($0).example.com")! }

        let text = try NostrEntity.profile(key, relays: hints).bech32
        let read = try NostrEntity(bech32: text)

        #expect(text.count <= 5_000)
        guard case .profile(let readKey, let readRelays) = read else {
            Issue.record("Not a profile: \(read)")
            return
        }
        #expect(readKey == key)
        #expect(readRelays.count == 113)
        #expect(readRelays == Array(hints.prefix(113)))
    }

    @Test func refusesAnIdentifierLongerThanAnNaddrHolds() throws {
        let author = try PublicKey(hexEncoded: Self.author)
        // Two bytes each in UTF-8: 255 bytes, then 256.
        let fits = String(repeating: "\u{E9}", count: 127) + "a"
        let tooLong = String(repeating: "\u{E9}", count: 128)
        let longest = try #require(Event.Address(kind: 30402, author: author, identifier: fits))
        let longer = try #require(Event.Address(kind: 30402, author: author, identifier: tooLong))

        #expect(try NostrEntity(bech32: NostrEntity.address(longest).bech32) == .address(longest))
        #expect(throws: NostrError.identifierTooLong) {
            try NostrEntity.address(longer).bech32
        }
    }

    @Test func readsBackAnIdentifierThatStartsWithAByteOrderMark() throws {
        let author = try PublicKey(hexEncoded: Self.author)
        let marked = try #require(Event.Address(kind: 30402, author: author, identifier: "\u{FEFF}bike"))

        #expect(try NostrEntity(bech32: NostrEntity.address(marked).bech32) == .address(marked))
    }

    @Test func readsAHintThatStartsWithAByteOrderMarkAsTheBytesSayNotAsTheRelayAfterIt() throws {
        let key = try PublicKey(hexEncoded: Self.author)
        let records = [
            TLVRecord(tag: 0, value: key.rawRepresentation),
            TLVRecord(tag: 1, value: Data("\u{FEFF}wss://relay.example.com".utf8))
        ]
        let text = Bech32.encode(try Bech32.tlv.encode(records), prefix: "nprofile")

        // Not a ws or wss URL as written, so it's dropped like any other.
        #expect(try NostrEntity(bech32: text) == .profile(key))
    }

    @Test(arguments: ["nrelay", "ncryptsec", "nsec", "lnurl", "note2"])
    func refusesWhatIsntAPersonAnEventOrAnAddress(prefix: String) {
        let text = Bech32.encode(Data(repeating: 7, count: 32), prefix: prefix)
        #expect(throws: NostrError.unsupportedEntity(prefix: prefix)) {
            try NostrEntity(bech32: text)
        }
    }

    @Test func refusesTextLongerThanFiveThousandCharacters() throws {
        let key = try PublicKey(hexEncoded: Self.author)
        var records = [TLVRecord(tag: 0, value: key.rawRepresentation)]
        records += Array(repeating: TLVRecord(tag: 9, value: Data(repeating: 1, count: 255)), count: 13)
        let text = Bech32.encode(try Bech32.tlv.encode(records), prefix: "nprofile")
        #expect(text.count > 5_000)

        #expect(throws: NostrError.invalidBech32) {
            try NostrEntity(bech32: text)
        }
    }

    @Test(arguments: MalformedLink.all)
    func refusesLinksWhoseRecordsAreWrong(_ link: MalformedLink) {
        let text = Bech32.encode(link.data, prefix: link.prefix)
        #expect(throws: link.error) {
            try NostrEntity(bech32: text)
        }
    }
}

/// A link that's valid bech32 but whose records NIP-19 doesn't allow, and what reading it throws.
struct MalformedLink: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let prefix: String
    let data: Data
    let error: NostrError

    /// A link of `records`, laid out as NIP-19's, then `trailing`.
    init(
        _ description: String, _ prefix: String, _ records: [(UInt64, Data)],
        trailing: Data = Data(), throws error: NostrError = .invalidBech32
    ) {
        testDescription = description
        self.prefix = prefix
        do {
            data = try Bech32.tlv.encode(records.map { TLVRecord(tag: $0.0, value: $0.1) }) + trailing
        } catch {
            preconditionFailure("Each value fits its record.")
        }
        self.error = error
    }

    // swiftlint:disable force_try
    /// The 32 bytes of ``NostrEntityTests/author``'s key and ``NostrEntityTests/eventID``, fixtures known to be hex.
    static let key = try! Hex.decode(NostrEntityTests.author)
    static let id = try! Hex.decode(NostrEntityTests.eventID)
    // swiftlint:enable force_try
    static let bike = Data("bike".utf8)

    static let all: [MalformedLink] = [
        MalformedLink("a profile without its key", "nprofile", [(1, Data("wss://relay.example.com".utf8))]),
        MalformedLink("a profile with two keys", "nprofile", [(0, key), (0, key)]),
        MalformedLink("a profile with a short key", "nprofile", [(0, key.dropLast())], throws: .invalidKey),
        MalformedLink("a record cut short", "nprofile", [(0, key)], trailing: Data([1, 30, 0x77])),
        MalformedLink("an event without its ID", "nevent", [(2, key), (3, kind(1))]),
        MalformedLink("an event with a short kind", "nevent", [(0, id), (3, Data([0, 0, 1]))]),
        MalformedLink("an event with a kind past 65,535", "nevent", [(0, id), (3, kind(65_536))]),
        MalformedLink("an event by a key off the curve", "nevent", [(0, id), (2, Data(repeating: 0xFF, count: 32))],
                      throws: .invalidKey),
        MalformedLink("an address without its author", "naddr", [(0, bike), (3, kind(30402))]),
        MalformedLink("an address without its kind", "naddr", [(0, bike), (2, key)]),
        MalformedLink("an address of a regular kind", "naddr", [(0, bike), (2, key), (3, kind(1))]),
        MalformedLink("a replaceable address with an identifier", "naddr", [(0, bike), (2, key), (3, kind(10003))]),
        MalformedLink("an identifier that isn't UTF-8", "naddr", [(0, Data([0xFF, 0xFE])), (2, key), (3, kind(30402))]),
        MalformedLink("an address with two kinds", "naddr", [(0, bike), (2, key), (3, kind(30402)), (3, kind(30403))])
    ]

    /// `number` as a link's kind record holds it: four bytes, big-endian.
    static func kind(_ number: UInt32) -> Data {
        Data((0..<4).map { UInt8(truncatingIfNeeded: number >> (24 - 8 * $0)) })
    }
}
