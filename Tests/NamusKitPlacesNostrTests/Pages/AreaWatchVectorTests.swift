import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// The relay vectors' `area-watch` area: the requests an ``AreaWatchRegistrar`` sends a matcher to register a watch
/// and to remove one, so a matcher's tests can check that they read what the kit sends. Each case runs through the
/// registrar on a stub server whose watches are at `/watch/v1/`, and the area's file holds the request's method, its
/// path, and its body exactly as it was sent. The NIP-98 credential each request carries is the `http-auth` area's.
@Suite(.timeLimit(.minutes(1)))
struct AreaWatchVectorTests {
    /// The watches' owner: a test key, which protects nothing.
    static let owner = PrivateKey(testSeed: "watch-owner")
    /// 15 January 2027, 08:00:00 UTC, in seconds since 1970: when every watch is registered.
    static let now = 1_800_000_000
    /// A sealed push pass, which the registrar hands on and never reads: bytes whose base64 holds a `+` and a `/`.
    static let pass = Data([0xFB, 0xFF, 0x00, 0x01])

    /// One request a registrar is asked for, and what it sends, worked out by hand.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        /// "register" or "unregister".
        let operation: String
        let id: String
        var cells: [String] = []
        var topics: [String] = []
        var labels: [String] = []
        var labelNamespace = "ugc"
        var kinds: [Int] = []
        var quietPeriodSeconds = 0
        var lifetimeSeconds = 0
        /// The request's method and path, or nil for a request the registrar refuses, which sends nothing.
        let request: (method: String, path: String)?
        /// The request's body, or nil for none.
        var body: String?

        var testDescription: String { name }
    }

    static let samples = [
        Sample(
            name: "register-a-saved-search",
            operation: "register",
            id: "saved-1",
            cells: ["tdr1v", "tdr1y"],
            topics: ["books", "bikes"],
            labels: ["free"],
            kinds: [30402],
            quietPeriodSeconds: 900,
            lifetimeSeconds: 30 * 86_400,
            request: ("PUT", "/watch/v1/saved-1"),
            body: """
                {"cells":["tdr1v","tdr1y"],"expires":1802592000,"kinds":[30402],"labelNamespace":"ugc",\
                "labels":["free"],"pass":"+/8AAQ==","quietPeriodSeconds":900,"topics":["bikes","books"]}
                """
        ),
        Sample(
            name: "register-any-topic-or-label",
            operation: "register",
            id: "saved-2",
            cells: ["u4pru"],
            kinds: [30402, 1],
            lifetimeSeconds: 86_400,
            request: ("PUT", "/watch/v1/saved-2"),
            body: """
                {"cells":["u4pru"],"expires":1800086400,"kinds":[1,30402],"labelNamespace":"ugc","labels":[],\
                "pass":"+/8AAQ==","quietPeriodSeconds":0,"topics":[]}
                """
        ),
        Sample(
            name: "register-cells-keep-the-covers-order",
            operation: "register",
            id: "saved-3",
            cells: ["tdr1y", "tdr1v", "tdr1t"],
            topics: ["lamps"],
            kinds: [30402],
            quietPeriodSeconds: 86_400,
            lifetimeSeconds: 7 * 86_400,
            request: ("PUT", "/watch/v1/saved-3"),
            body: """
                {"cells":["tdr1y","tdr1v","tdr1t"],"expires":1800604800,"kinds":[30402],"labelNamespace":"ugc",\
                "labels":[],"pass":"+/8AAQ==","quietPeriodSeconds":86400,"topics":["lamps"]}
                """
        ),
        Sample(
            name: "register-labels-under-a-catalogues-namespace",
            operation: "register",
            id: "saved-4",
            cells: ["tdr1v"],
            labels: ["boxed", "as-new"],
            labelNamespace: "org.example.catalogue",
            kinds: [30402],
            quietPeriodSeconds: 3_600,
            lifetimeSeconds: 86_400,
            request: ("PUT", "/watch/v1/saved-4"),
            body: """
                {"cells":["tdr1v"],"expires":1800086400,"kinds":[30402],"labelNamespace":"org.example.catalogue",\
                "labels":["as-new","boxed"],"pass":"+/8AAQ==","quietPeriodSeconds":3600,"topics":[]}
                """
        ),
        Sample(
            name: "register-a-quiet-period-past-the-lifetime-is-the-lifetime",
            operation: "register",
            id: "saved-5",
            cells: ["tdr1v"],
            kinds: [30402],
            quietPeriodSeconds: 7 * 86_400,
            lifetimeSeconds: 86_400,
            request: ("PUT", "/watch/v1/saved-5"),
            body: """
                {"cells":["tdr1v"],"expires":1800086400,"kinds":[30402],"labelNamespace":"ugc","labels":[],\
                "pass":"+/8AAQ==","quietPeriodSeconds":86400,"topics":[]}
                """
        ),
        Sample(
            name: "register-an-id-is-one-path-segment",
            operation: "register",
            id: "saved/6 b",
            cells: ["tdr1v"],
            kinds: [30402],
            lifetimeSeconds: 86_400,
            request: ("PUT", "/watch/v1/saved%2F6%20b"),
            body: """
                {"cells":["tdr1v"],"expires":1800086400,"kinds":[30402],"labelNamespace":"ugc","labels":[],\
                "pass":"+/8AAQ==","quietPeriodSeconds":0,"topics":[]}
                """
        ),
        Sample(
            name: "register-a-lifetime-past-30-days-is-refused",
            operation: "register",
            id: "saved-7",
            cells: ["tdr1v"],
            kinds: [30402],
            lifetimeSeconds: 30 * 86_400 + 1,
            request: nil
        ),
        Sample(name: "unregister", operation: "unregister", id: "saved-1", request: ("DELETE", "/watch/v1/saved-1")),
        Sample(
            name: "unregister-an-id-is-one-path-segment",
            operation: "unregister",
            id: "saved/6 b",
            request: ("DELETE", "/watch/v1/saved%2F6%20b")
        )
    ]

    /// A case's input: what the registrar is asked, each field a registration has left out of a removal.
    struct Input: Encodable, Sendable {
        let operation: String
        let id: String
        var cells: [String]?
        var kinds: [Int]?
        var labelNamespace: String?
        var labels: [String]?
        /// How long the watch lasts, in whole seconds, from `now`.
        var lifetimeSeconds: Int?
        /// When it's registered, in seconds since 1970.
        var now: Int?
        /// The push pass, in base64.
        var pass: String?
        var quietPeriodSeconds: Int?
        var topics: [String]?

        init(_ sample: Sample) {
            operation = sample.operation
            id = sample.id
            guard sample.operation == "register" else {
                return
            }
            cells = sample.cells
            kinds = sample.kinds
            labelNamespace = sample.labelNamespace
            labels = sample.labels
            lifetimeSeconds = sample.lifetimeSeconds
            now = AreaWatchVectorTests.now
            pass = AreaWatchVectorTests.pass.base64EncodedString()
            quietPeriodSeconds = sample.quietPeriodSeconds
            topics = sample.topics
        }
    }

    /// What the registrar sends: the request's method, path, and body with its media type; or that it refused.
    struct Expect: Encodable, Sendable, Equatable {
        var method: String?
        var path: String?
        var contentType: String?
        var body: String?
        var refused: Bool?
    }

    /// What the registrar sends for `sample`, on a stub server that takes every request.
    static func expect(for sample: Sample) async throws -> Expect {
        let server = StubServer(responses: [.status(204)])
        let date = Date(timeIntervalSince1970: TimeInterval(now))
        let registrar = AreaWatchRegistrar(
            endpoint: server.baseURL.appending(path: "watch/v1/"),
            signer: FakeSigner(owner),
            labelNamespace: sample.labelNamespace,
            route: server.makeRoute(),
            timeout: nil,
            clock: ImmediateClock(),
            now: { date }
        )
        do {
            if sample.operation == "register" {
                try await registrar.register(
                    sample.id,
                    cover: AreaCover(cells: sample.cells.compactMap(Geohash.init(rawValue:))),
                    query: AreaPostQuery(topics: Set(sample.topics), labels: Set(sample.labels)),
                    kinds: Set(sample.kinds.map(Event.Kind.init(rawValue:))),
                    quietPeriod: .seconds(sample.quietPeriodSeconds),
                    pushPass: pass,
                    lifetime: .seconds(sample.lifetimeSeconds)
                )
            } else {
                try await registrar.unregister(sample.id)
            }
        } catch {
            #expect(server.requests.isEmpty)
            return Expect(refused: true)
        }
        let request = try #require(server.requests.first)
        return Expect(
            method: request.method.rawValue,
            path: request.url.path(),
            contentType: request.value(forHTTPHeaderField: "Content-Type"),
            body: request.body.isEmpty ? nil : String(decoding: request.body, as: UTF8.self)
        )
    }

    @Test(arguments: samples)
    func eachRequestIsWhatAMatcherReads(_ sample: Sample) async throws {
        let expected = sample.request.map { request in
            Expect(
                method: request.method,
                path: request.path,
                contentType: sample.body == nil ? nil : "application/json",
                body: sample.body
            )
        }
        #expect(try await Self.expect(for: sample) == expected ?? Expect(refused: true))
    }

    @Test func theAreaWatchAreaIsWhatTheKitSends() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            let expect = try await Self.expect(for: sample)
            cases.append(RelayVectors.Case(sample.name, input: Input(sample), expect: expect))
        }
        try RelayVectors.check(area: "area-watch", cases)
    }
}
