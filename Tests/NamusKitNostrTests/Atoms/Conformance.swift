import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import NamusKitWire
import Testing

// The fixtures this kit trades with two independent Nostr implementations, so that each checks the other's output:
// nostr-tools, in JavaScript, and the relay module's Go packages in relay/. Tools/nostr-conformance/run.sh runs the
// check: the output tests write this kit's fixtures, nostr-tools' checker verifies them and writes its own, the relay
// module's conformance tests open them and write theirs, and the input tests verify both here.
//
// Without NOSTR_CONFORMANCE_DIR, as in a plain `swift test`, the output tests still build their fixtures and read them
// back, but write nothing, and the input tests of each implementation's fixtures are skipped: no Node, no Go, no files.
//
// Every protocol value in a fixture is the exact JSON text the implementation wrote, kept as a string, so the other
// side reads the bytes that would go over the wire. The rest is plain JSON, the same shape from either side.

/// The conformance check's folder, its people and its fixture files.
enum Conformance {
    /// The environment variable that names the check's folder.
    static let directoryVariable = "NOSTR_CONFORMANCE_DIR"

    /// The check's folder, while Tools/nostr-conformance/run.sh runs; nil otherwise.
    static let directory: URL? = {
        guard let path = ProcessInfo.processInfo.environment[directoryVariable], !path.isEmpty else { return nil }
        return URL(filePath: path, directoryHint: .isDirectory)
    }()

    /// The folder this kit's fixtures go in.
    static let outputDirectory = directory?.appending(path: "namuskit-nostr", directoryHint: .isDirectory)

    /// Another implementation whose fixtures this kit reads, by the folder it writes them in.
    enum Source: String {
        /// nostr-tools, whose fixtures Tools/nostr-conformance/check.mjs writes from the parts in this kit's.
        case nostrTools = "nostr-tools"
        /// The relay module's Go packages in relay/, whose conformance tests write fixtures from parts of their own.
        case relayModule = "relay-go"

        /// The folder this implementation's fixtures are in, once it has written them; nil until then.
        var directory: URL? {
            guard let folder = Conformance.directory?.appending(path: rawValue, directoryHint: .isDirectory),
                  FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else {
                return nil
            }
            return folder
        }
    }

    /// This kit's name in its fixtures.
    static let implementation = "NamusKitNostr"

    /// The people in the fixtures, with keys from NamusKitTesting's seeds, never real ones.
    static let people: [String: PrivateKey] = [
        "alice": PrivateKey(testSeed: "alice"),
        "bob": PrivateKey(testSeed: "bob")
    ]

    /// The people's keys as fixtures write them.
    static var keys: [String: KeyFixture] {
        people.mapValues(KeyFixture.init)
    }

    /// The key of the person named `name` in a fixture.
    static func key(_ name: String, sourceLocation: SourceLocation = #_sourceLocation) throws -> PrivateKey {
        try #require(people[name], "No one is called \(name)", sourceLocation: sourceLocation)
    }

    /// The pairs of people whose conversation keys the check agrees, each as whose private key and whose public key.
    static let agreements = [("alice", "bob"), ("bob", "alice"), ("alice", "alice")]

    /// How long a text this kit seals for the check: long enough for NIP-44's six-byte length, which the default
    /// limits don't seal. Opening keeps the default limits, so the check shows what an app opens without changing them.
    static let sealingLimits = ConversationKey.Limits(maximumSealedLength: 200_000)

    /// The conversation key the person called `name` shares with the one called `other`, sealing within
    /// ``sealingLimits``.
    static func conversationKey(_ name: String, with other: String) throws -> ConversationKey {
        try ConversationKey(privateKey: key(name), publicKey: key(other).publicKey, limits: sealingLimits)
    }

    /// The date the fixtures are made at, in whole seconds.
    static let now = Int(fixedNow.timeIntervalSince1970)

    /// The relay the client messages are for.
    static let relay = relayURL

    /// The challenge the relay sends.
    static let challenge = "challenge-1"

    /// The subscription the subscription messages are about.
    static let subscriptionID = "inbox"

    /// Writes `fixture` as `name` in this kit's folder, while a check runs; does nothing otherwise.
    static func write(_ fixture: some Encodable, as name: String) throws {
        guard let outputDirectory else { return }
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(fixture).write(to: outputDirectory.appending(path: name))
    }

    /// Reads `source`'s fixture `name`.
    static func read<Fixture: Decodable>(
        _ type: Fixture.Type,
        from name: String,
        of source: Source,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws -> Fixture {
        let folder = try #require(
            source.directory,
            "\(source.rawValue) hasn't written its fixtures",
            sourceLocation: sourceLocation
        )
        let data = try Data(contentsOf: folder.appending(path: name))
        return try JSONDecoder().decode(type, from: data)
    }
}

extension Conformance {
    /// An event both sides sign from the same parts: nostr-tools signs the ones this kit wrote, by name.
    struct EventSample {
        let name: String
        let signer: String
        let event: UnsignedEvent
    }

    /// The events signed for the check: every kind class, tags of every shape, both ends of the date range, and
    /// content that needs every escape JSON has and some it mustn't use.
    static var eventSamples: [EventSample] {
        get throws {
            let alice = try key("alice").publicKey
            let bob = try key("bob").publicKey
            let referenced = try Event.ID(hexEncoded: String(repeating: "ab", count: 32))
            let otherRelay = URL(string: "wss://relay.example.org")!
            func sample(
                _ name: String,
                by signer: String = "alice",
                kind: Event.Kind = .textNote,
                tags: [Event.Tag] = [],
                content: String = "",
                at date: Date = fixedNow
            ) throws -> EventSample {
                let author = try key(signer).publicKey
                let event = UnsignedEvent(author: author, kind: kind, tags: tags, content: content, createdAt: date)
                return EventSample(name: name, signer: signer, event: event)
            }
            let escapes = "quote \" backslash \\ slash / tab \t return \r newline \n form feed \u{0C} "
                + "backspace \u{08} unit separator \u{1F} delete \u{7F} line separator \u{2028} "
                + "paragraph separator \u{2029} byte order mark \u{FEFF} clef 𝄞 nul \u{0} end"
            var samples = [
                try sample("metadata", kind: .metadata, content: #"{"about":"A key for tests","name":"alice"}"#),
                try sample(
                    "text note with tags",
                    tags: [
                        .publicKey(bob, relay: otherRelay), .event(referenced, relay: relayURL),
                        Event.Tag("t", ["nostr"]), Event.Tag("subject", ["Plans"])
                    ],
                    content: "Hello, Nostr"
                ),
                try sample("text note with every escape", content: escapes),
                try sample("empty content"),
                try sample(
                    "tags of every shape",
                    tags: [Event.Tag("t"), Event.Tag("e", [""]), Event.Tag("x", ["", "", ""])]
                ),
                try sample(
                    "follow list",
                    kind: .followList,
                    tags: [
                        Event.Tag("p", [bob.hexEncodedString(), otherRelay.absoluteString, "bob"]),
                        .publicKey(alice)
                    ]
                ),
                try sample("deletion", kind: .deletion, tags: [.event(referenced)], content: "posted by mistake"),
                try sample(
                    "reaction",
                    by: "bob",
                    kind: .reaction,
                    tags: [.event(referenced), .publicKey(alice)],
                    content: "+"
                ),
                try sample(
                    "relay list",
                    kind: .relayList,
                    tags: [
                        Event.Tag("r", [relayURL.absoluteString]),
                        Event.Tag("r", [otherRelay.absoluteString, "write"])
                    ]
                ),
                try sample("ephemeral", kind: 20_001, content: "typing"),
                try sample(
                    "article",
                    kind: 30_023,
                    tags: [Event.Tag("d", ["an-article"]), Event.Tag("title", ["Words"])],
                    content: SampleText.words(400)
                ),
                try sample("largest kind", kind: 65_535, content: "the last kind"),
                try sample("earliest date", content: "1970", at: Date(timeIntervalSince1970: 0)),
                try sample(
                    "latest date",
                    content: "2⁵³ − 1 seconds",
                    at: Date(timeIntervalSince1970: TimeInterval(JSONValue.largestExactInteger))
                ),
                try sample(
                    "direct message relays",
                    by: "bob",
                    kind: .directMessageRelays,
                    tags: [Event.Tag("relay", [relayURL.absoluteString])]
                )
            ]
            for (index, text) in SampleText.edgeCases.enumerated() {
                samples.append(try sample("sample text \(index)", by: "bob", content: text))
            }
            return samples
        }
    }

    /// The text sealed with NIP-44: both ends of the two-byte length's range, the six-byte length beyond it, each side
    /// of the padding's steps, and text whose bytes aren't its characters.
    static var plaintexts: [(name: String, text: String)] {
        let longestTwoByte = ConversationKey.Limits.longestShortLength
        var texts: [(String, String)] = [
            ("one byte", "a"),
            ("32 bytes", String(repeating: "b", count: 32)),
            ("33 bytes", String(repeating: "c", count: 33)),
            ("256 bytes", String(repeating: "d", count: 256)),
            ("257 bytes", String(repeating: "e", count: 257)),
            ("longest two-byte length", String(SampleText.words(20_000).prefix(longestTwoByte))),
            ("shortest six-byte length", String(SampleText.words(20_000).prefix(longestTwoByte + 1))),
            ("100,000 bytes of four-byte characters", String(repeating: "\u{1F984}", count: 25_000))
        ]
        for (index, text) in SampleText.edgeCases.enumerated() where !text.isEmpty {
            texts.append(("sample text \(index)", text))
        }
        return texts
    }
}

// MARK: - The fixtures

/// A key as fixtures write it: secret and public, in hex and in NIP-19's forms. This kit and nostr-tools give every
/// form; the relay module, naming each person by their key's seed, gives the public key, and its npub in some files.
struct KeyFixture: Codable, Equatable {
    var secretKey: String?
    var publicKey: String
    var nsec: String?
    var npub: String?

    init(_ key: PrivateKey) {
        secretKey = Hex.encode(key.rawRepresentation)
        publicKey = key.publicKey.hexEncodedString()
        nsec = key.nsec
        npub = key.publicKey.npub
    }
}

/// `events.json`: signed events of many kinds and, from this kit and nostr-tools, an unsigned rumor.
struct EventsFixture: Codable {
    struct Entry: Codable {
        var name: String
        var signer: String
        var json: String
        /// The event's ID in its `note` form (NIP-19); the relay module's events give none.
        var note: String?
        var replaceable: Bool
        var ephemeral: Bool
        var addressable: Bool
    }

    struct Rumor: Codable {
        var name: String
        var author: String
        var json: String
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var events: [Entry]
    /// The rumors; the relay module's events have none, and its rumors are in its gift wraps.
    var rumors: [Rumor]?
}

/// `nip44.json`: conversation keys, and payloads sealed for them.
struct NIP44Fixture: Codable {
    struct Agreement: Codable {
        /// Whose private key, by name.
        var privateKey: String
        /// Whose public key, by name.
        var publicKey: String
        var conversationKey: String
    }

    struct Payload: Codable {
        var name: String
        var sender: String
        var recipient: String
        var plaintext: String
        /// The nonce, in hex, so the other side can seal the same payload.
        var nonce: String
        var payload: String
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var conversationKeys: [Agreement]
    var payloads: [Payload]
}

/// `gift-wraps.json`: gift wraps (NIP-59) and the rumor each holds.
struct GiftWrapsFixture: Codable {
    struct Wrap: Codable {
        var name: String
        var sender: String
        var recipient: String
        var wrap: String
        var rumor: String
    }

    var implementation: String
    var keys: [String: KeyFixture]
    /// When the wraps were made; the seals and wraps are dated up to `dateSpread` seconds before.
    var now: Int
    var dateSpread: Int
    var wraps: [Wrap]
}

/// `filters.json`: filters, events, and which events each filter matches.
struct FiltersFixture: Codable {
    struct NamedEvent: Codable {
        var name: String
        var json: String
    }

    struct Entry: Codable {
        var name: String
        var json: String
        /// The names of the events the filter matches.
        var matches: [String]
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var events: [NamedEvent]
    var filters: [Entry]
}

/// `client-messages.json`: what a client sends a relay: a subscription, its end, a publication, and responses to the
/// relay's challenge (NIP-42).
struct ClientMessagesFixture: Codable {
    struct Authentication: Codable {
        var signer: String
        var text: String
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var relay: String
    var now: Int
    var challenge: String
    var subscriptionID: String
    var filters: [String]
    var published: String
    var request: String
    var close: String
    var publish: String
    var authentications: [Authentication]
}

/// `relay-messages.json`, from this kit only: what a relay sends a client, for nostr-tools' client to read.
struct RelayMessagesFixture: Codable {
    struct Messages: Codable {
        var event: String
        var endOfStoredEvents: String
        var accepted: String
        var refused: String
        var closed: String
        var notice: String
        var challenge: String

        /// Every message, in the order a relay might send them.
        var all: [String] {
            [event, endOfStoredEvents, accepted, refused, closed, notice, challenge]
        }
    }

    var implementation: String
    var keys: [String: KeyFixture]
    var subscriptionID: String
    var filters: [String]
    /// The event the relay sends the subscription.
    var event: String
    /// The events the client publishes: the relay accepts the first and refuses the second.
    var accepted: String
    var refused: String
    var refusal: String
    var closing: String
    var notice: String
    var challenge: String
    var messages: Messages
}
