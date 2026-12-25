import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The tags an area post's event carries for its place and what it's about, written around the feed's own: one `g` for
/// each cell of the scope's chain, coarsest first, a `t` for each topic, and the labels under one NIP-32 namespace.
struct AreaTagsTests {
    let alice = PrivateKey(testSeed: "alice").publicKey
    let date = Date(timeIntervalSince1970: 1_800_000_000)

    func cell(_ text: String) throws -> Geohash {
        try #require(Geohash(rawValue: text))
    }

    func event(
        _ draft: AreaPost<Notice>.Draft,
        in mapping: AreaEventMapping<NoticeCodec> = AreaEventMapping(codec: NoticeCodec())
    ) throws -> UnsignedEvent {
        try mapping.event(for: draft, author: alice, createdAt: date)
    }

    func draft(
        in scope: AreaScope,
        persistence: AreaPost<Notice>.Persistence = .stored,
        topics: Set<String> = [],
        labels: Set<String> = [],
        expirationDate: Date? = nil
    ) -> AreaPost<Notice>.Draft {
        AreaPost<Notice>.Draft(
            body: Notice(text: "Found: a blue umbrella", mood: "glad"),
            scope: scope,
            persistence: persistence,
            topics: topics,
            labels: labels,
            expirationDate: expirationDate
        )
    }

    // MARK: The scope

    @Test func aChainGivesOneGForEachLengthCoarsestFirst() throws {
        let event = try event(draft(in: AreaScope(try cell("u4pruydqqvj"), lengths: 3...6)))

        #expect(event.tags(named: "g").map(\.fields) == [["g", "u4p"], ["g", "u4pr"], ["g", "u4pru"], ["g", "u4pruy"]])
    }

    @Test func aChainWithGapsWritesOnlyItsOwnCells() throws {
        let scope = try #require(AreaScope(cells: [try cell("u4pru"), try cell("u4p")]))

        #expect(try event(draft(in: scope)).tags(named: "g").map(\.fields) == [["g", "u4p"], ["g", "u4pru"]])
    }

    @Test func aScopeFinerThanTheMaximumIsRefused() throws {
        let homes = AreaEventMapping(codec: NoticeCodec(), maximumScopeLength: 6)
        let scope = AreaScope(try cell("u4pruyd"), lengths: 3...7)

        #expect(throws: AreaPostError.invalid(field: "g")) { try event(draft(in: scope), in: homes) }
        let coarser = try event(draft(in: AreaScope(try cell("u4pruyd"), lengths: 3...6)), in: homes)
        #expect(coarser.tags(named: "g").count == 4)
    }

    // MARK: Topics and labels

    @Test func topicsAreTTagsInOrder() throws {
        let event = try event(draft(in: AreaScope(try cell("u4pru"), lengths: 5...5), topics: ["lost", "found"]))

        #expect(event.tags(named: "t").map(\.fields) == [["t", "found"], ["t", "lost"]])
    }

    @Test func labelsCarryTheNamespaceTheAppConfigures() throws {
        let market = AreaEventMapping(codec: NoticeCodec(), labelNamespace: "market")
        let scope = AreaScope(try cell("u4pru"), lengths: 5...5)
        let event = try event(draft(in: scope, labels: ["new", "free"]), in: market)

        #expect(event.tags(named: "L").map(\.fields) == [["L", "market"]])
        #expect(event.tags(named: "l").map(\.fields) == [["l", "free", "market"], ["l", "new", "market"]])
    }

    @Test func withoutACatalogueLabelsAreUserGenerated() throws {
        let event = try event(draft(in: AreaScope(try cell("u4pru"), lengths: 5...5), labels: ["free"]))

        #expect(event.tags(named: "L").map(\.fields) == [["L", "ugc"]])
        #expect(event.tags(named: "l").map(\.fields) == [["l", "free", "ugc"]])
    }

    @Test func noLabelsNameNoNamespace() throws {
        let event = try event(draft(in: AreaScope(try cell("u4pru"), lengths: 5...5)))

        #expect(event.tags(named: "L").isEmpty)
        #expect(event.tags(named: "l").isEmpty)
    }

    // MARK: The whole event

    @Test func anEventHoldsTheCodecsTagsThenTheAreas() throws {
        let draft = draft(
            in: AreaScope(try cell("u4pruy"), lengths: 4...6),
            persistence: .replaceable(try #require(AreaPost<Notice>.Key(rawValue: "umbrella"))),
            topics: ["found"],
            labels: ["free"],
            expirationDate: Date(timeIntervalSince1970: 1_800_086_400)
        )

        let event = try event(draft)

        #expect(event.kind == NoticeCodec.replaceable)
        #expect(event.author == alice)
        #expect(event.createdAt == date)
        #expect(event.content == "Found: a blue umbrella")
        #expect(event.tags.map(\.fields) == [
            ["mood", "glad"],
            ["d", "umbrella"],
            ["g", "u4pr"], ["g", "u4pru"], ["g", "u4pruy"],
            ["t", "found"],
            ["L", "ugc"], ["l", "free", "ugc"],
            ["expiration", "1800086400"]
        ])
    }

    @Test(arguments: ["d", "g", "t", "L", "l", "expiration"])
    func aCodecMayNotWriteTheTagsTheMappingOwns(name: String) throws {
        let forging = AreaEventMapping(codec: NoticeCodec(extraTags: [Event.Tag(name, ["u4pruy"])]))

        #expect(throws: AreaPostError.invalid(field: name)) {
            try event(draft(in: AreaScope(try cell("u4pru"), lengths: 5...5)), in: forging)
        }
    }
}
