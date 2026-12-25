import Foundation
import NamusKitAPI
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `http-auth` area: the NIP-98 credentials (kind 27235) the kits put in a request's
/// `Authorization` header, for each method, URL, body and date, so a server's tests can check that they take what the
/// kits send. Each sample holds the tags NIP-98 gives its credential, and the area's file holds the header and the
/// event in it.
///
/// One test key signs them all, through a ``FakeSigner``, whose signatures are the same on every run. BIP-340
/// signatures carry randomness, so a server never makes one again to compare it: it checks the event's ID against its
/// fields and the signature against the ID and the key.
@Suite(.timeLimit(.minutes(1)))
struct HTTPAuthVectorTests {
    /// The key every credential is signed by: a test key, which protects nothing.
    static let author = PrivateKey(testSeed: "http-author")
    /// 1 January 2026, 00:00:00 UTC, and 15 June 2026, 12:30:00 UTC.
    static let newYear = 1_767_225_600
    static let midJune = 1_781_526_600
    /// 15 January 2027, 08:00:00 UTC: when the `area-watch` vectors' watches are registered.
    static let watchesRegistered = 1_800_000_000

    /// One request: what it is, and the tags NIP-98 gives its credential, worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let method: String
        let url: String
        /// The request's body as UTF-8 text, or nil for a request without one.
        var body: String?
        /// When the credential is signed, in seconds since 1970: its `created_at`.
        let createdAt: Int
        /// The `u` tag, the `method` tag, and for a body that isn't empty the `payload` tag: its SHA-256 as
        /// `shasum -a 256` gives it.
        let tags: [[String]]

        var testDescription: String { name }
    }

    static let samples = [
        Sample(
            name: "put-with-a-json-body",
            method: "PUT",
            url: "https://relay.example.com/watch/v1/saved-1",
            body: #"{"name":"lamp"}"#,
            createdAt: newYear,
            tags: [
                ["u", "https://relay.example.com/watch/v1/saved-1"],
                ["method", "PUT"],
                ["payload", "c9911142467923550b9b264f31d22f7820e4c4d41f885b01e256693f732d0696"]
            ]
        ),
        Sample(
            name: "delete-without-a-body",
            method: "DELETE",
            url: "https://relay.example.com/watch/v1/saved-1",
            createdAt: newYear,
            tags: [["u", "https://relay.example.com/watch/v1/saved-1"], ["method", "DELETE"]]
        ),
        Sample(
            name: "get-keeps-the-query",
            method: "GET",
            url: "https://api.example.com/v1/items?view=full&sort=new",
            createdAt: midJune,
            tags: [["u", "https://api.example.com/v1/items?view=full&sort=new"], ["method", "GET"]]
        ),
        Sample(
            name: "post-with-a-text-body",
            method: "POST",
            url: "https://api.example.org/v1/notes",
            body: "chair, wooden, free to collect",
            createdAt: midJune,
            tags: [
                ["u", "https://api.example.org/v1/notes"],
                ["method", "POST"],
                ["payload", "14144372fe3b943ebed0bd6c4f53ce88f0fdd13f4c513616cda3f51c4b8b12a6"]
            ]
        ),
        Sample(
            name: "an-empty-body-names-no-payload",
            method: "PUT",
            url: "https://api.example.com/v1/items/42",
            body: "",
            createdAt: newYear,
            tags: [["u", "https://api.example.com/v1/items/42"], ["method", "PUT"]]
        ),
        Sample(
            name: "a-fragment-is-left-out",
            method: "GET",
            url: "https://api.example.com/v1/items/42#photos",
            createdAt: newYear,
            tags: [["u", "https://api.example.com/v1/items/42"], ["method", "GET"]]
        ),
        // The `area-watch` registration of the ID "saved/6 b", which its one path segment carries percent-encoded, at
        // that area's date: the `u` tag is the URL as it's sent, still encoded, never its decoded path.
        Sample(
            name: "a-percent-encoded-path-stays-encoded",
            method: "PUT",
            url: "https://relay.example.com/watch/v1/saved%2F6%20b",
            body: """
                {"cells":["tdr1v"],"expires":1800086400,"kinds":[30402],"labelNamespace":"ugc","labels":[],\
                "pass":"+/8AAQ==","quietPeriodSeconds":0,"topics":[]}
                """,
            createdAt: watchesRegistered,
            tags: [
                ["u", "https://relay.example.com/watch/v1/saved%2F6%20b"],
                ["method", "PUT"],
                ["payload", "0aa062c16e55a5f244733c55470a79ef34b7b4cea5c3b1e0fdc16a2f65fc810e"]
            ]
        )
    ]

    /// A case's input: the request a credential is made for, by whom, and when.
    struct Input: Encodable, Sendable {
        /// The signing key's public key, in hex.
        let author: String
        /// Left out for a request without a body.
        let body: String?
        let createdAt: Int
        let method: String
        let url: String

        init(_ sample: Sample) {
            author = HTTPAuthVectorTests.author.publicKey.hexEncodedString()
            body = sample.body
            createdAt = sample.createdAt
            method = sample.method
            url = sample.url
        }
    }

    /// What the kit makes of it: the header's value, and the signed event in it.
    struct Expect: Encodable, Sendable {
        let authorization: String
        let event: Event
    }

    /// The credential the kit makes for `sample`.
    static func authorization(for sample: Sample) async throws -> HTTPAuthorization {
        try await HTTPAuthorization(
            url: try #require(URL(string: sample.url)),
            method: HTTPMethod(rawValue: sample.method),
            body: sample.body.map { Data($0.utf8) },
            createdAt: Date(timeIntervalSince1970: TimeInterval(sample.createdAt)),
            signedBy: FakeSigner(author)
        )
    }

    /// The event in a `Nostr <base64>` header, read as a server reads it: strictly, its ID and signature checked.
    static func event(in header: String) throws -> Event {
        #expect(header.hasPrefix("Nostr "))
        let json = try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count))))
        return try Event(parsing: json)
    }

    @Test(arguments: samples)
    func eachCredentialIsSignedAsNIP98Says(_ sample: Sample) async throws {
        let event = try Self.event(in: try await Self.authorization(for: sample).headerValue)

        #expect(event.kind.rawValue == 27235)
        #expect(event.author == Self.author.publicKey)
        #expect(event.content.isEmpty)
        #expect(event.createdAt == Date(timeIntervalSince1970: TimeInterval(sample.createdAt)))
        #expect(event.tags.map(\.fields) == sample.tags)
    }

    @Test func theHTTPAuthAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            let header = try await Self.authorization(for: sample).headerValue
            let expect = Expect(authorization: header, event: try Self.event(in: header))
            cases.append(RelayVectors.Case(sample.name, input: Input(sample), expect: expect))
        }
        try RelayVectors.check(area: "http-auth", cases)
    }
}
