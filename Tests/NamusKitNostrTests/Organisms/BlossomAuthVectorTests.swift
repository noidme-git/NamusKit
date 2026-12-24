import Foundation
@testable import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `blossom-auth` area: the kind-24242 authorizations a ``BlossomClient`` sends a Blossom server
/// (BUD-01), for each action, blob, server, date and lifetime, so a blob server's tests can check that they take what
/// the kit sends. Each sample holds what BUD-01 says its event's tags are, and the area's file holds the
/// `Authorization` header the client makes and the event in it.
///
/// One test key signs them all, through a ``FakeSigner``, whose signatures are the same on every run. BIP-340
/// signatures carry randomness, so a server never makes one again to compare it: it checks the event's ID against its
/// fields and the signature against the ID and the key. `BlossomClientTests` shows the client's requests carry this
/// header; here it's made directly, for a server on a fixed host.
@Suite(.timeLimit(.minutes(1)))
struct BlossomAuthVectorTests {
    /// The key every authorization is signed by: a test key, which protects nothing.
    static let author = PrivateKey(testSeed: "blob-author")
    /// The SHA-256 of "hello" and of "other", as `shasum -a 256` gives them.
    static let helloHash = "2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824"
    static let otherHash = "d9298a10d1b0735837dc4bd85dac641b0f3cef27a47e5d53a54f2f3f5b2fcffa"
    /// 1 January 2026, 00:00:00 UTC, and 15 June 2026, 12:30:00 UTC.
    static let newYear = 1_767_225_600
    static let midJune = 1_781_526_600

    /// One authorization: what it's for, and the tags BUD-01 gives it, worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        /// The `t` tag: "upload" or "delete".
        let action: String
        /// The `x` tag: the blob's SHA-256.
        let hash: String
        let server: URL
        /// When it's signed, in seconds since 1970: its `created_at`.
        let createdAt: Int
        /// How long it's good for, in seconds.
        let lifetime: Int
        /// The `expiration` tag: `createdAt` and `lifetime` added up.
        let expiration: String
        /// The `server` tag: the server's host, in lower case, without its port or path.
        let serverTag: String

        var testDescription: String { name }
    }

    static let samples = [
        Sample(
            name: "upload",
            action: "upload",
            hash: helloHash,
            server: URL(string: "https://media.example.com/")!,
            createdAt: newYear,
            lifetime: 600,
            expiration: "1767226200",
            serverTag: "media.example.com"
        ),
        Sample(
            name: "delete",
            action: "delete",
            hash: helloHash,
            server: URL(string: "https://media.example.com/")!,
            createdAt: newYear,
            lifetime: 600,
            expiration: "1767226200",
            serverTag: "media.example.com"
        ),
        Sample(
            name: "upload-good-for-an-hour",
            action: "upload",
            hash: otherHash,
            server: URL(string: "https://media.example.com/")!,
            createdAt: midJune,
            lifetime: 3600,
            expiration: "1781530200",
            serverTag: "media.example.com"
        ),
        Sample(
            name: "server-tag-is-the-host-in-lower-case-without-port-or-path",
            action: "upload",
            hash: helloHash,
            server: URL(string: "https://Blobs.Example.org:8443/media/")!,
            createdAt: newYear,
            lifetime: 600,
            expiration: "1767226200",
            serverTag: "blobs.example.org"
        )
    ]

    /// A case's input: what the client is asked to authorize, and by whom.
    struct Input: Encodable, Sendable {
        let action: String
        /// The signing key's public key, in hex.
        let author: String
        let createdAt: Int
        let lifetimeSeconds: Int
        let server: String
        let sha256: String

        init(_ sample: Sample) {
            action = sample.action
            author = BlossomAuthVectorTests.author.publicKey.hexEncodedString()
            createdAt = sample.createdAt
            lifetimeSeconds = sample.lifetime
            server = sample.server.absoluteString
            sha256 = sample.hash
        }
    }

    /// What the client makes of it: the header's value, and the signed event in it.
    struct Expect: Encodable, Sendable {
        let authorization: String
        let event: Event
    }

    /// The `Authorization` header's value the client makes for `sample`.
    static func authorization(for sample: Sample) async throws -> String {
        let action = try #require(BlossomClient.Action(rawValue: sample.action))
        let date = Date(timeIntervalSince1970: TimeInterval(sample.createdAt))
        let client = BlossomClient(
            servers: [sample.server],
            authorizationLifetime: .seconds(sample.lifetime),
            clock: ImmediateClock(),
            now: { date }
        )
        return try await client.authorization(action, of: sample.hash, on: sample.server, signedBy: FakeSigner(author))
    }

    /// The event in a `Nostr <base64>` header, read as a server reads it: strictly, its ID and signature checked.
    static func event(in header: String) throws -> Event {
        #expect(header.hasPrefix("Nostr "))
        let json = try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count))))
        return try Event(parsing: json)
    }

    @Test(arguments: samples)
    func eachAuthorizationIsSignedAsBUD01Says(_ sample: Sample) async throws {
        let event = try Self.event(in: try await Self.authorization(for: sample))

        #expect(event.kind.rawValue == 24242)
        #expect(event.author == Self.author.publicKey)
        #expect(event.createdAt == Date(timeIntervalSince1970: TimeInterval(sample.createdAt)))
        #expect(event.tags.map(\.fields) == [
            ["t", sample.action],
            ["x", sample.hash],
            ["expiration", sample.expiration],
            ["server", sample.serverTag]
        ])
    }

    @Test func theBlossomAuthAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            let header = try await Self.authorization(for: sample)
            let expect = Expect(authorization: header, event: try Self.event(in: header))
            cases.append(RelayVectors.Case(sample.name, input: Input(sample), expect: expect))
        }
        try RelayVectors.check(area: "blossom-auth", cases)
    }
}
