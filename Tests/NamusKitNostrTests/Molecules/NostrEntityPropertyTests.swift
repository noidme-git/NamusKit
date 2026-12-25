import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

/// Share links (NIP-19) over generated people, events and addresses: each link this kit writes reads back as the same
/// value, whatever records of types NIP-19 doesn't define are added to it, and no text over 5,000 characters, or
/// private key, reads as a link.
struct NostrEntityPropertyTests {
    /// How many values each property is checked on.
    static let runs = 300

    @Test func everyLinkReadsBackAsTheValueItWasWrittenFrom() throws {
        var random = SeededRandomNumberGenerator(seed: 19)
        var made: [String: Int] = [:]
        for _ in 0..<Self.runs {
            let entity = Self.entity(using: &random)
            made[Self.name(of: entity), default: 0] += 1
            #expect(try NostrEntity(bech32: entity.bech32) == entity)
        }
        // Each case is made often, so the property holds for all three.
        #expect(made.keys.sorted() == ["address", "event", "profile"])
        #expect(made.values.allSatisfy { $0 > Self.runs / 5 })
    }

    @Test func recordsOfTypesNIP19DoesntDefineChangeNothing() throws {
        var random = SeededRandomNumberGenerator(seed: 62)
        for _ in 0..<Self.runs {
            let entity = Self.entity(using: &random)
            let (prefix, data) = try Bech32.decode(entity.bech32)
            var records = try Bech32.tlv.decode(data)
            for _ in 0..<Int.random(in: 1...3, using: &random) {
                let type = UInt64.random(in: 4...255, using: &random)
                let count = Int.random(in: 0...40, using: &random)
                let unknown = TLVRecord(tag: type, value: random.nextBytes(count: count))
                records.insert(unknown, at: Int.random(in: 0...records.count, using: &random))
            }
            let text = Bech32.encode(try Bech32.tlv.encode(records), prefix: prefix)

            #expect(try NostrEntity(bech32: text) == entity)
        }
    }

    @Test func noTextOverFiveThousandCharactersIsRead() throws {
        var random = SeededRandomNumberGenerator(seed: 5_000)
        for _ in 0..<50 {
            let entity = Self.entity(using: &random)
            let (prefix, data) = try Bech32.decode(entity.bech32)
            var records = try Bech32.tlv.decode(data)
            // Records of unknown types, until the data is just past what 5,000 characters hold.
            var byteCount = data.count
            while byteCount <= Bech32.maximumDataCount(prefix: prefix) {
                let type = UInt64.random(in: 4...255, using: &random)
                let count = Int.random(in: 0...255, using: &random)
                records.append(TLVRecord(tag: type, value: random.nextBytes(count: count)))
                byteCount += 2 + count
            }
            let text = Bech32.encode(try Bech32.tlv.encode(records), prefix: prefix)

            #expect(text.utf8.count > 5_000)
            #expect(throws: NostrError.invalidBech32) {
                try NostrEntity(bech32: text)
            }
        }
    }

    @Test func noPrivateKeyReadsAsALink() {
        var random = SeededRandomNumberGenerator(seed: 1)
        for _ in 0..<50 {
            let key = PrivateKey(testSeed: "key \(random.next())")
            #expect(throws: NostrError.unsupportedEntity(prefix: "nsec")) {
                try NostrEntity(bech32: key.nsec)
            }
        }
    }
}

// MARK: - Generated values

extension NostrEntityPropertyTests {
    /// The characters identifiers are made of: letters, digits, the colons and slashes addresses hold, letters of
    /// other scripts, a byte order mark, which a reader that drops one at the start of text loses, and emoji, one of
    /// them four scalars that take 15 bytes in UTF-8; 16 of those still fit an `naddr`'s 255.
    static let identifierCharacters = Array(
        "abcxyz019-_:/. \u{E9}\u{6F22}\u{5B57}\u{FEFF}\u{1F6B2}\u{1F469}\u{1F3FD}\u{200D}\u{1F4BB}"
    )

    /// A person, an event or an address, each a third of the time, with what each may carry.
    static func entity(using random: inout SeededRandomNumberGenerator) -> NostrEntity {
        let hints = relays(using: &random)
        switch Int.random(in: 0..<3, using: &random) {
        case 0:
            return .profile(key(using: &random), relays: hints)
        case 1:
            let author = Bool.random(using: &random) ? key(using: &random) : nil
            let kind = Event.Kind(rawValue: Int.random(in: 0...65_535, using: &random))
            return .event(
                eventID(using: &random), relays: hints, author: author, kind: Bool.random(using: &random) ? kind : nil
            )
        default:
            return .address(address(using: &random), relays: hints)
        }
    }

    static func key(using random: inout SeededRandomNumberGenerator) -> PublicKey {
        PrivateKey(testSeed: "person \(random.next())").publicKey
    }

    static func eventID(using random: inout SeededRandomNumberGenerator) -> Event.ID {
        do {
            return try Event.ID(rawRepresentation: random.nextBytes(count: 32))
        } catch {
            preconditionFailure("Any 32 bytes are an event ID.")
        }
    }

    /// An addressable kind's address with any identifier, or a replaceable kind's with the empty one.
    static func address(using random: inout SeededRandomNumberGenerator) -> Event.Address {
        let author = key(using: &random)
        let made: Event.Address? = if Bool.random(using: &random) {
            Event.Address(
                kind: Event.Kind(rawValue: Int.random(in: 30_000..<40_000, using: &random)),
                author: author,
                identifier: String((0..<Int.random(in: 0...16, using: &random)).map { _ in
                    identifierCharacters.randomElement(using: &random) ?? "a"
                })
            )
        } else {
            Event.Address(
                kind: [0, 3, Int.random(in: 10_000..<20_000, using: &random)]
                    .map(Event.Kind.init(rawValue:)).randomElement(using: &random) ?? .metadata,
                author: author
            )
        }
        guard let made else { preconditionFailure("Addressable and replaceable kinds have addresses.") }
        return made
    }

    /// No relays to four, ws or wss, some with a port or a path.
    static func relays(using random: inout SeededRandomNumberGenerator) -> [URL] {
        (0..<Int.random(in: 0...4, using: &random)).map { _ in
            let scheme = Bool.random(using: &random) ? "wss" : "ws"
            let port = Bool.random(using: &random) ? ":\(Int.random(in: 1...65_535, using: &random))" : ""
            let path = Bool.random(using: &random) ? "/inbox" : ""
            let host = "relay\(Int.random(in: 0...999, using: &random)).example.com"
            guard let url = URL(string: "\(scheme)://\(host)\(port)\(path)") else {
                preconditionFailure("Each generated relay is a URL.")
            }
            return url
        }
    }

    /// The case's name, to count what was made.
    static func name(of entity: NostrEntity) -> String {
        switch entity {
        case .profile: "profile"
        case .event: "event"
        case .address: "address"
        }
    }
}
