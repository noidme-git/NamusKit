import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `lists` area: mute lists (NIP-51, kind 10000), and a set's `d` tag, as the kit writes them and as
/// it reads the ones other clients write: which public tags are people, events, addresses, topics and words, and which
/// it keeps as other tags, as they are, so a relay reads a list's public items as the kits do. Each sample holds what
/// NIP-51 says its event reads as, opened by its owner or read without opening, and the area's committed file holds
/// what the kit reads. Private items are sealed with a random nonce, and only their owner opens them, so no case holds
/// any.
@Suite(.timeLimit(.minutes(1)))
struct ListVectorTests {
    /// What a list reads as, for a relay: its identifier, and its public items.
    struct Reading: Sendable, Equatable {
        let identifier: String?
        let publicItems: [ListEvent.Item]
    }

    /// Where a sample's event comes from.
    enum Source: Sendable {
        /// A list the kit writes.
        case written(ListEvent)
        /// An event of a kind with tags of these fields and this content, as another client may write it.
        case fields(Event.Kind, [[String]], content: String)
    }

    /// A list event and what it reads as.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let source: Source
        let reading: Reading

        var testDescription: String { name }

        /// A list the kit writes, which reads back as itself.
        init(_ name: String, writing list: ListEvent) {
            self.name = name
            source = .written(list)
            reading = Reading(identifier: list.identifier, publicItems: list.publicItems)
        }

        /// An event of `kind` with tags of these fields and `content`, and what it reads as.
        init(
            _ name: String,
            kind: Event.Kind = .muteList,
            fields: [[String]],
            content: String = "",
            identifier: String? = nil,
            reading publicItems: [ListEvent.Item]
        ) {
            self.name = name
            source = .fields(kind, fields, content: content)
            reading = Reading(identifier: identifier, publicItems: publicItems)
        }

        /// The sample's event, signed by its owner.
        func event() async throws -> Event {
            let unsigned: UnsignedEvent
            switch source {
            case .written(let list):
                unsigned = try await list.unsigned(sealedBy: ListVectorTests.owner, createdAt: VectorEvents.date)
            case let .fields(kind, fields, content):
                unsigned = UnsignedEvent(
                    author: ListVectorTests.owner.publicKey,
                    kind: kind,
                    tags: try fields.map { try Event.Tag(fields: $0) },
                    content: content,
                    createdAt: VectorEvents.date
                )
            }
            return try VectorEvents.signed(unsigned, by: VectorEvents.member)
        }
    }

    /// Whose lists the samples are.
    static let owner = LocalSigner(VectorEvents.member)

    static let reporter = VectorEvents.reporter.publicKey
    static let reporterHex = reporter.hexEncodedString()
    static let noteHex = VectorEvents.note.hexEncodedString()

    static let samples = written + fromOtherClients

    /// Lists as the kit writes them.
    static let written = [
        Sample(
            "mute-list-of-each-kind-of-item",
            writing: ListEvent(
                kind: .muteList,
                publicItems: [
                    .person(reporter), .event(VectorEvents.note), .address(VectorEvents.listing),
                    .topic("bicycles"), .word("free bike")
                ]
            )
        ),
        Sample("mute-list-with-no-items", writing: ListEvent(kind: .muteList)),
        Sample(
            "set-of-people-with-its-identifier",
            writing: ListEvent(
                kind: 30000,
                identifier: "neighbours",
                publicItems: [.person(reporter), .person(VectorEvents.moderator.publicKey)]
            )
        )
    ]

    /// Lists as other clients may write them.
    static let fromOtherClients = [
        Sample(
            "person-with-a-relay-and-a-name-is-another-tag",
            fields: [["p", reporterHex, "wss://relay.example.com", "Neighbour"]],
            reading: [.other(Event.Tag("p", [reporterHex, "wss://relay.example.com", "Neighbour"]))]
        ),
        Sample(
            "event-with-a-relay-is-another-tag",
            fields: [["e", noteHex, "wss://relay.example.com"]],
            reading: [.other(Event.Tag("e", [noteHex, "wss://relay.example.com"]))]
        ),
        Sample(
            "key-in-uppercase-is-another-tag",
            fields: [["p", reporterHex.uppercased()]],
            reading: [.other(Event.Tag("p", [reporterHex.uppercased()]))]
        ),
        Sample(
            "tags-that-name-nothing-are-other-tags",
            fields: [["p", "not-a-key"], ["e", "not-an-id"], ["a", "not-an-address"], ["t", ""], ["word", ""], ["p"]],
            reading: [
                .other(Event.Tag("p", ["not-a-key"])), .other(Event.Tag("e", ["not-an-id"])),
                .other(Event.Tag("a", ["not-an-address"])), .other(Event.Tag("t", [""])),
                .other(Event.Tag("word", [""])), .other(Event.Tag("p"))
            ]
        ),
        Sample(
            "tags-of-other-names-are-kept",
            fields: [["emoji", "bike", "https://example.com/bike.png"], ["r", "https://example.com"]],
            reading: [
                .other(Event.Tag("emoji", ["bike", "https://example.com/bike.png"])),
                .other(Event.Tag("r", ["https://example.com"]))
            ]
        ),
        Sample(
            "set-identifier-is-its-first-d-tag",
            kind: 30000,
            fields: [["p", reporterHex], ["d", "neighbours"], ["d", "street"]],
            identifier: "neighbours",
            reading: [.person(reporter), .other(Event.Tag("d", ["street"]))]
        ),
        Sample(
            "private-items-sealed-with-nip04-leave-the-public-ones",
            fields: [["word", "spoiler"]],
            content: "c2VhbGVkIGVsc2V3aGVyZQ==?iv=MDEyMzQ1Njc4OWFiY2RlZg==",
            reading: [.word("spoiler")]
        )
    ]

    /// What the kit reads `event` as, opened as its owner's.
    static func reading(of event: Event) async throws -> Reading {
        let list = try await ListEvent(opening: event, with: owner)
        return Reading(identifier: list.identifier, publicItems: list.publicItems)
    }

    @Test(arguments: samples)
    func eachSampleReadsAsTheNIPSays(_ sample: Sample) async throws {
        let event = try await sample.event()
        #expect(try await Self.reading(of: event) == sample.reading)
        let unopened = ListEvent(unopened: event)
        #expect(Reading(identifier: unopened.identifier, publicItems: unopened.publicItems) == sample.reading)
    }

    @Test func theListsAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            let event = try await sample.event()
            let expectation = Expectation(try await Self.reading(of: event))
            cases.append(RelayVectors.Case(sample.name, input: ["event": event], expect: expectation))
        }
        try RelayVectors.check(area: "lists", cases)
    }
}

extension ListVectorTests {
    /// A case's `expect`: the list's identifier, when it has one, and its public items in order.
    struct Expectation: Encodable, Sendable {
        let identifier: String?
        let publicItems: [ExpectedItem]

        init(_ reading: Reading) {
            identifier = reading.identifier
            publicItems = reading.publicItems.map(ExpectedItem.init)
        }
    }

    /// A public item: its `type`, `person`, `event`, `address`, `topic` or `word`, and the key, ID, address or words
    /// that name it; or `other`, and the tag's fields as they are.
    struct ExpectedItem: Encodable, Sendable {
        let type: String
        let value: String?
        let tag: [String]?

        init(_ item: ListEvent.Item) {
            let named: (type: String, value: String)? = switch item {
            case .person(let key): ("person", key.hexEncodedString())
            case .event(let id): ("event", id.hexEncodedString())
            case .address(let address): ("address", address.tagValue)
            case .topic(let topic): ("topic", topic)
            case .word(let word): ("word", word)
            case .other: nil
            }
            type = named?.type ?? "other"
            value = named?.value
            tag = named == nil ? item.tag.fields : nil
        }
    }
}
