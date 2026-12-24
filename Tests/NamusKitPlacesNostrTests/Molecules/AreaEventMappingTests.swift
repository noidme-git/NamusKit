import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// An area post as a Nostr event and back: the kind the feed's codec gives for how the post is kept, and the event read
/// back into the post, every tag checked.
struct AreaEventMappingTests {
    let alice = PrivateKey(testSeed: "alice")
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func scope(_ cell: String = "u4pruy", lengths: ClosedRange<Int> = 3...6) throws -> AreaScope {
        AreaScope(try #require(Geohash(rawValue: cell)), lengths: lengths)
    }

    func draft(_ persistence: AreaPost<Notice>.Persistence) throws -> AreaPost<Notice>.Draft {
        AreaPost<Notice>.Draft(
            body: Notice(text: "Found: a blue umbrella"), scope: try scope(), persistence: persistence
        )
    }

    func key(_ text: String) throws -> AreaPost<Notice>.Key {
        try #require(AreaPost<Notice>.Key(rawValue: text))
    }

    // MARK: How a post is kept

    @Test func eachPersistenceTakesTheCodecsKindForIt() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())

        let kinds = try [AreaPost<Notice>.Persistence.ephemeral, .stored, .replaceable(key("umbrella"))].map {
            try mapping.event(for: draft($0), author: alice.publicKey, createdAt: date).kind
        }

        #expect(kinds == [NoticeCodec.ephemeral, NoticeCodec.stored, NoticeCodec.replaceable])
    }

    @Test func aPersistenceTheFeedDoesntKeepIsUnsupported() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec(kindsByPersistence: ["stored": NoticeCodec.stored]))

        #expect(throws: AreaPostError.unsupported) {
            try mapping.event(for: draft(.ephemeral), author: alice.publicKey, createdAt: date)
        }
    }

    @Test(arguments: [
        // A stored post in a kind relays don't keep, keep only the newest of, or keep by address.
        ("stored", Event.Kind(rawValue: 20_000)), ("stored", 10_002), ("stored", 30_000),
        // An ephemeral post in a kind relays keep.
        ("ephemeral", 1), ("ephemeral", 30_000),
        // A replaceable post in a kind with no address for its key.
        ("replaceable", 1), ("replaceable", 10_002), ("replaceable", 20_000)
    ])
    func aKindThatDoesntKeepThePostAsItsPersistenceSaysIsUnsupported(persistence: String, kind: Event.Kind) throws {
        let codec = NoticeCodec(kinds: [kind], kindsByPersistence: [persistence: kind])
        let mapping = AreaEventMapping(codec: codec)
        let persistence: AreaPost<Notice>.Persistence = switch persistence {
        case "ephemeral": .ephemeral
        case "stored": .stored
        default: .replaceable(try key("umbrella"))
        }

        #expect(throws: AreaPostError.unsupported) {
            try mapping.event(for: draft(persistence), author: alice.publicKey, createdAt: date)
        }
    }

    @Test func aKindTheCodecDoesntReadIsUnsupported() throws {
        // Its posts could never be read back.
        let mapping = AreaEventMapping(codec: NoticeCodec(kinds: [NoticeCodec.ephemeral, NoticeCodec.replaceable]))

        #expect(throws: AreaPostError.unsupported) {
            try mapping.event(for: draft(.stored), author: alice.publicKey, createdAt: date)
        }
    }

    @Test func whatTheCodecThrowsComesBack() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())
        let empty = AreaPost<Notice>.Draft(body: Notice(text: ""), scope: try scope())

        #expect(throws: AreaPostError.invalid(field: "content")) {
            try mapping.event(for: empty, author: alice.publicKey, createdAt: date)
        }
    }

    @Test func aKeyTooLongForAnAddressIsInvalid() throws {
        // 57 bytes fit beside "30000:", the author's 64 hex digits and a colon, in a post's 128; 58 don't.
        let mapping = AreaEventMapping(codec: NoticeCodec())
        let fits = try key(String(repeating: "k", count: 57))
        let tooLong = try key(String(repeating: "k", count: 58))

        #expect(try mapping.event(for: draft(.replaceable(fits)), author: alice.publicKey, createdAt: date)
            .identifier == fits.rawValue)
        #expect(throws: AreaPostError.invalid(field: "d")) {
            try mapping.event(for: draft(.replaceable(tooLong)), author: alice.publicKey, createdAt: date)
        }
    }
}
