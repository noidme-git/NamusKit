import Foundation
import NamusKitCore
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

    // MARK: Reading an event back

    /// An event of the feed's stored kind, made by hand with `tags`, signed by Alice.
    func event(
        kind: Event.Kind = NoticeCodec.stored,
        tags: [Event.Tag],
        content: String = "Found: a blue umbrella"
    ) throws -> Event {
        try UnsignedEvent(author: alice.publicKey, kind: kind, tags: tags, content: content, createdAt: date)
            .signed(with: alice)
    }

    /// `g` tags for `cells`, as an event carries them.
    static func cells(_ cells: String...) -> [Event.Tag] {
        cells.map { Event.Tag("g", [$0]) }
    }

    @Test func aStoredPostRoundTrips() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec(), labelNamespace: "market")
        let draft = AreaPost<Notice>.Draft(
            body: Notice(text: "Found: a blue umbrella", mood: "glad"),
            scope: try scope(),
            topics: ["found", "umbrellas"],
            labels: ["free"],
            expirationDate: Date(timeIntervalSince1970: 1_800_086_400)
        )
        let event = try mapping.event(for: draft, author: alice.publicKey, createdAt: date).signed(with: alice)

        let post = try #require(mapping.post(from: event))

        #expect(post == AreaPost(
            id: try #require(AreaPost<Notice>.ID(rawValue: event.id.hexEncodedString())),
            author: try #require(PersonID(rawValue: alice.publicKey.npub)),
            scope: draft.scope,
            topics: ["found", "umbrellas"],
            labels: ["free"],
            creationDate: date,
            expirationDate: Date(timeIntervalSince1970: 1_800_086_400),
            body: Notice(text: "Found: a blue umbrella", mood: "glad")
        ))
    }

    @Test func aReplaceablePostIsKnownByItsAddress() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())
        let replaceable = try draft(.replaceable(key("umbrella")))
        let unsigned = try mapping.event(for: replaceable, author: alice.publicKey, createdAt: date)

        let post = try #require(mapping.post(from: try unsigned.signed(with: alice)))

        #expect(post.address?.rawValue == "30000:\(alice.publicKey.hexEncodedString()):umbrella")
    }

    @Test func anEphemeralOrStoredPostHasNoAddress() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())

        for persistence in [AreaPost<Notice>.Persistence.ephemeral, .stored] {
            let unsigned = try mapping.event(for: draft(persistence), author: alice.publicKey, createdAt: date)
            let post = try #require(mapping.post(from: try unsigned.signed(with: alice)))
            #expect(post.address == nil)
        }
    }

    @Test(arguments: [
        // No cells at all.
        [],
        // Two cells of one length.
        AreaEventMappingTests.cells("u4p", "u4q"), AreaEventMappingTests.cells("u4p", "u4pr", "u4px"),
        // A finest cell outside a coarser one.
        AreaEventMappingTests.cells("u4p", "u4pr", "v4pru"),
        // A cell finer than the feed's maximum, about a home.
        AreaEventMappingTests.cells("u4p", "u4pr", "u4pru", "u4pruy", "u4pruyd"),
        // Cells as relays wouldn't match them, in capitals, or that aren't cells.
        AreaEventMappingTests.cells("U4P", "U4PR"), AreaEventMappingTests.cells("u4p", "u4a"),
        AreaEventMappingTests.cells("u4p", ""), [Event.Tag("g")]
    ])
    func aForgedChainIsRefused(tags: [Event.Tag]) throws {
        let mapping = AreaEventMapping(codec: NoticeCodec(), maximumScopeLength: 6)

        #expect(mapping.post(from: try event(tags: tags)) == nil)
    }

    @Test func aChainWithGapsIsReadInAnyOrder() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec(), maximumScopeLength: 6)

        let post = try #require(mapping.post(from: try event(tags: Self.cells("u4pruy", "u4p"))))

        #expect(post.scope.cells.map(\.rawValue) == ["u4p", "u4pruy"])
    }

    @Test func anotherFeedsEventIsSkipped() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())

        #expect(mapping.post(from: try event(kind: .reaction, tags: Self.cells("u4pru"))) == nil)
    }

    @Test func aBodyTheCodecRefusesIsSkipped() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())

        #expect(mapping.post(from: try event(tags: Self.cells("u4pru"), content: "")) == nil)
    }

    @Test func anAddressableEventWithoutAKeyIsSkipped() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())

        for tags in [Self.cells("u4pru"), Self.cells("u4pru") + [.identifier("")]] {
            #expect(mapping.post(from: try event(kind: NoticeCodec.replaceable, tags: tags)) == nil)
        }
    }

    @Test func anEventOfAKindKeptOncePerAuthorIsSkipped() throws {
        // Relays keep one event of a kind from 10000 to 19999 for each author, so it can't be one post of many.
        let mapping = AreaEventMapping(codec: NoticeCodec(kinds: [NoticeCodec.stored, 10_002]))

        #expect(mapping.post(from: try event(kind: 10_002, tags: Self.cells("u4pru"))) == nil)
    }

    @Test func anAddressableEventWhoseKeyMakesTooLongAnAddressIsSkipped() throws {
        // As on the way out: 57 bytes fit beside "30000:", the author's 64 hex digits and a colon; 58 don't.
        let mapping = AreaEventMapping(codec: NoticeCodec())
        func post(keyLength: Int) throws -> AreaPost<Notice>? {
            let key = Event.Tag.identifier(String(repeating: "k", count: keyLength))
            return mapping.post(from: try event(kind: NoticeCodec.replaceable, tags: Self.cells("u4pru") + [key]))
        }

        #expect(try post(keyLength: 57)?.address != nil)
        #expect(try post(keyLength: 58) == nil)
    }

    @Test func onlyTheFeedsNamespaceGivesLabels() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec(), labelNamespace: "market")
        let tags = Self.cells("u4pru") + [
            Event.Tag("L", ["other"]), Event.Tag("l", ["free", "other"]),
            Event.Tag("L", ["market"]), Event.Tag("l", ["new", "market"]), Event.Tag("l", ["boxed"])
        ]

        #expect(mapping.post(from: try event(tags: tags))?.labels == ["new"])
    }

    @Test func theFirstExpirationInWholeSecondsCounts() throws {
        let mapping = AreaEventMapping(codec: NoticeCodec())
        func expiry(_ values: String...) throws -> Date? {
            let tags = Self.cells("u4pru") + values.map { Event.Tag("expiration", [$0]) }
            return try #require(mapping.post(from: try event(tags: tags))).expirationDate
        }

        #expect(try expiry("1800086400", "1800000001") == Date(timeIntervalSince1970: 1_800_086_400))
        #expect(try expiry("soon") == nil)
        #expect(try expiry("-1") == nil)
        #expect(try expiry() == nil)
    }
}
