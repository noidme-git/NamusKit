import Foundation
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `labels` area: label events (NIP-32) as the kit writes them and as it reads the ones other
/// clients write, with the namespace a label has when none is declared and the marks it drops, the labels an event
/// carries about itself, and content warnings (NIP-36), so a relay reads labels as the kits do. Each sample holds what
/// the NIPs say its event reads as, and the area's committed file holds what the kit reads.
struct LabelVectorTests {
    /// What an event reads as: a label event's labels, or its refusal; any other event's labels about itself and its
    /// content warning.
    enum Reading: Sendable, Equatable {
        case labels(LabelEvent)
        case refused(NostrError)
        case selfLabels([LabelEvent.Label], warning: ContentWarningTag?)
    }

    /// An event and what it reads as.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let event: UnsignedEvent
        let reading: Reading

        var testDescription: String { name }

        /// Labels the kit writes, which read back as themselves.
        init(_ name: String, writing labels: LabelEvent) {
            self.name = name
            event = labels.unsigned(author: VectorEvents.moderator.publicKey, createdAt: VectorEvents.date)
            reading = .labels(labels)
        }

        /// An event of `kind` with `tags`, as the kit's helpers or another client may write it, and what it reads as.
        init(_ name: String, kind: Event.Kind = .label, tags: [Event.Tag], reading: Reading) {
            self.name = name
            event = UnsignedEvent(
                author: VectorEvents.moderator.publicKey,
                kind: kind,
                tags: tags,
                content: kind == .label ? "" : "Fresh bread every morning",
                createdAt: VectorEvents.date
            )
            self.reading = reading
        }

        /// An event of `kind` with tags of these fields.
        init(_ name: String, kind: Event.Kind = .label, fields: [[String]], reading: Reading) {
            self.init(name, kind: kind, tags: fields.map { Event.Tag($0[0], Array($0.dropFirst())) }, reading: reading)
        }
    }

    static let member = VectorEvents.member.publicKey
    static let memberHex = member.hexEncodedString()
    static let note = VectorEvents.note
    static let noteHex = note.hexEncodedString()

    static let samples = written + fromOtherClients + refusals + selfLabels + contentWarnings

    /// A label in `namespace`.
    static func label(_ value: String, in namespace: String) -> LabelEvent.Label {
        LabelEvent.Label(namespace: namespace, value: value)
    }

    /// Label events as the kit writes them.
    static let written = [
        Sample(
            "label-an-address",
            writing: LabelEvent(labels: [label("removed", in: "moderation")], targets: [.address(VectorEvents.listing)])
        ),
        Sample(
            "label-each-kind-of-target",
            writing: LabelEvent(
                labels: [label("off-topic", in: "example.topics")],
                targets: [
                    .event(note), .person(member), .address(VectorEvents.listing),
                    .relay(URL(string: "wss://relay.example.com")!), .topic("bicycles")
                ],
                comment: "Checked by hand"
            )
        ),
        Sample(
            "label-each-namespace-declared-once",
            writing: LabelEvent(
                labels: [
                    label("removed", in: "moderation"), label("bicycles", in: "example.topics"),
                    label("warning", in: "moderation")
                ],
                targets: [.event(note)]
            )
        ),
        Sample(
            "label-tags-of-the-labellers-own-follow",
            writing: LabelEvent(
                labels: [label("held", in: "moderation")],
                targets: [.event(note)],
                tags: [.expiration(VectorEvents.date.addingTimeInterval(86_400))]
            )
        )
    ]

    /// Label events as other clients may write them.
    static let fromOtherClients = [
        Sample(
            "label-with-no-mark-and-no-namespace-declared-is-ugc",
            fields: [["l", "cheerful"], ["e", noteHex]],
            reading: .labels(LabelEvent(labels: [label("cheerful", in: "ugc")], targets: [.event(note)]))
        ),
        Sample(
            "label-with-a-mark-and-no-namespace-declared-keeps-its-mark",
            fields: [["l", "cheerful", "example.mood"], ["p", memberHex]],
            reading: .labels(LabelEvent(labels: [label("cheerful", in: "example.mood")], targets: [.person(member)]))
        ),
        Sample(
            "label-marks-no-declared-namespace-names-are-dropped",
            fields: [
                ["L", "example.mood"], ["l", "cheerful", "example.mood"], ["l", "calm", "example.other"],
                ["l", "sunny"], ["e", noteHex]
            ],
            reading: .labels(LabelEvent(labels: [label("cheerful", in: "example.mood")], targets: [.event(note)]))
        ),
        Sample(
            "label-tags-that-name-nothing-stay-tags",
            fields: [["L", "moderation"], ["l", "held", "moderation"], ["e", "not-an-id"], ["t", ""], ["p", memberHex]],
            reading: .labels(LabelEvent(
                labels: [label("held", in: "moderation")],
                targets: [.person(member)],
                tags: [Event.Tag("e", ["not-an-id"]), Event.Tag("t", [""])]
            ))
        ),
        Sample(
            "label-r-tags-that-name-no-relay-stay-tags",
            fields: [
                ["L", "moderation"], ["l", "held", "moderation"], ["r", "bikes"], ["r", "https://relay.example.com"],
                ["r", "not a relay"], ["r", "wss://"], ["r", "wss://relay.example.com"]
            ],
            reading: .labels(LabelEvent(
                labels: [label("held", in: "moderation")],
                targets: [.relay(URL(string: "wss://relay.example.com")!)],
                tags: [
                    Event.Tag("r", ["bikes"]), Event.Tag("r", ["https://relay.example.com"]),
                    Event.Tag("r", ["not a relay"]), Event.Tag("r", ["wss://"])
                ]
            ))
        )
    ]

    /// Label events the kit refuses.
    static let refusals = [
        Sample(
            "label-with-no-target",
            fields: [["L", "moderation"], ["l", "held", "moderation"]],
            reading: .refused(.malformedEvent)
        ),
        Sample(
            "label-whose-targets-name-nothing",
            fields: [["l", "held"], ["e", "not-an-id"]],
            reading: .refused(.malformedEvent)
        ),
        Sample(
            "label-whose-r-tag-names-no-relay",
            fields: [["l", "held"], ["r", "not-a-relay"]],
            reading: .refused(.malformedEvent)
        )
    ]

    /// Labels events carry about themselves, written with the kit's helpers or by other clients.
    static let selfLabels = [
        Sample(
            "self-labels-of-a-listing",
            kind: .classifiedListing,
            tags: [
                .identifier("bicycle"), .labelNamespace("example.condition"),
                .label(label("used", in: "example.condition"))
            ],
            reading: .selfLabels([label("used", in: "example.condition")], warning: nil)
        ),
        Sample(
            "self-labels-with-no-namespace-declared-are-ugc",
            kind: .textNote,
            fields: [["l", "cheerful"]],
            reading: .selfLabels([label("cheerful", in: "ugc")], warning: nil)
        ),
        Sample(
            "self-labels-marks-no-declared-namespace-names-are-dropped",
            kind: .textNote,
            fields: [["L", "example.mood"], ["l", "calm", "example.other"], ["l", "cheerful", "example.mood"]],
            reading: .selfLabels([label("cheerful", in: "example.mood")], warning: nil)
        ),
        Sample("no-labels-and-no-warning", kind: .textNote, fields: [], reading: .selfLabels([], warning: nil))
    ]

    /// Content warnings, written with the kit's helper or by other clients.
    static let contentWarnings = [
        Sample(
            "content-warning-with-a-reason",
            kind: .textNote,
            tags: [.contentWarning("Flashing lights")],
            reading: .selfLabels([], warning: ContentWarningTag(reason: "Flashing lights"))
        ),
        Sample(
            "content-warning-without-a-reason",
            kind: .textNote,
            tags: [.contentWarning()],
            reading: .selfLabels([], warning: ContentWarningTag())
        ),
        Sample(
            "content-warning-with-an-empty-reason-has-none",
            kind: .textNote,
            fields: [["content-warning", ""]],
            reading: .selfLabels([], warning: ContentWarningTag())
        ),
        Sample(
            "content-warning-the-first-counts",
            kind: .textNote,
            fields: [["content-warning", "Loud sounds"], ["content-warning", "Flashing lights"]],
            reading: .selfLabels([], warning: ContentWarningTag(reason: "Loud sounds"))
        ),
        Sample(
            "content-warning-beside-self-labels",
            kind: .textNote,
            tags: [
                .labelNamespace("example.content"), .label(label("bright", in: "example.content")),
                .contentWarning("Flashing lights")
            ],
            reading: .selfLabels(
                [label("bright", in: "example.content")], warning: ContentWarningTag(reason: "Flashing lights")
            )
        )
    ]

    /// What the kit reads `event` as.
    static func reading(of event: Event) -> Reading {
        guard event.kind == .label else { return .selfLabels(event.selfLabels, warning: event.contentWarning) }
        do {
            return .labels(try LabelEvent(parsing: event))
        } catch {
            return .refused(error)
        }
    }

    @Test(arguments: samples)
    func eachSampleReadsAsTheNIPsSay(_ sample: Sample) throws {
        let event = try VectorEvents.signed(sample.event, by: VectorEvents.moderator)
        #expect(Self.reading(of: event) == sample.reading)
    }

    @Test func theLabelsAreaIsWhatTheKitMakes() throws {
        let cases = try Self.samples.map { sample in
            let event = try VectorEvents.signed(sample.event, by: VectorEvents.moderator)
            return RelayVectors.Case(sample.name, input: ["event": event], expect: Expectation(Self.reading(of: event)))
        }
        try RelayVectors.check(area: "labels", cases)
    }
}

extension LabelVectorTests {
    /// A case's `expect`: a label event's labels, targets, comment and other tags, or the word for why it's refused;
    /// for any other event, its labels about itself and its content warning, if it has one.
    struct Expectation: Encodable, Sendable {
        var labels: [ExpectedLabel]?
        var targets: [ExpectedTarget]?
        var comment: String?
        var tags: [[String]]?
        var refused: String?
        var selfLabels: [ExpectedLabel]?
        var contentWarning: ExpectedWarning?

        init(_ reading: Reading) {
            switch reading {
            case .labels(let event):
                labels = event.labels.map(ExpectedLabel.init)
                targets = event.targets.map(ExpectedTarget.init)
                comment = event.comment
                tags = event.tags.map(\.fields)
            case .refused(let error):
                refused = VectorEvents.refusal(error)
            case .selfLabels(let labels, let warning):
                selfLabels = labels.map(ExpectedLabel.init)
                contentWarning = warning.map { ExpectedWarning(reason: $0.reason) }
            }
        }
    }

    /// A label: its namespace and value.
    struct ExpectedLabel: Encodable, Sendable {
        let namespace: String
        let value: String

        init(_ label: LabelEvent.Label) {
            namespace = label.namespace
            value = label.value
        }
    }

    /// Something labelled: `event`, `person`, `address`, `relay` or `topic`, and the ID, key, address, URL or word that
    /// names it.
    struct ExpectedTarget: Encodable, Sendable {
        let type: String
        let value: String

        init(_ target: LabelEvent.Target) {
            let named: (type: String, value: String) = switch target {
            case .event(let id): ("event", id.hexEncodedString())
            case .person(let key): ("person", key.hexEncodedString())
            case .address(let address): ("address", address.tagValue)
            case .relay(let url): ("relay", url.absoluteString)
            case .topic(let topic): ("topic", topic)
            }
            type = named.type
            value = named.value
        }
    }

    /// A content warning, and its reason when it has one.
    struct ExpectedWarning: Encodable, Sendable {
        let reason: String?
    }
}
