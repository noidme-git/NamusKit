import CryptoKit
import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Testing

/// An area watch registrar on a stub matcher: what it sends to register a watch and to remove one, each request with a
/// NIP-98 credential the watch's owner signs, and what the matcher's answers mean.
@Suite(.timeLimit(.minutes(1)))
struct AreaWatchRegistrarTests {
    /// The watch's owner: a test key, which protects nothing.
    static let owner = PrivateKey(testSeed: "watch-owner")
    /// 15 January 2027, 08:00:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    /// Two cells of length 5, side by side: what the watch covers.
    static let cover = AreaCover(cells: ["tdr1v", "tdr1y"].compactMap(Geohash.init(rawValue:)))
    /// A sealed push pass, which the registrar hands on and never reads: bytes whose base64 holds a `+` and a `/`.
    static let pass = Data([0xFB, 0xFF, 0x00, 0x01])
    /// 30 days, the longest a watch lasts.
    static let month = Duration.seconds(30 * 86_400)

    /// A registrar for the watches at `server`'s `/watch/v1/`, signing as `signer`, the owner by default.
    static func registrar(
        _ server: StubServer,
        signer: some NostrSigner = FakeSigner(owner),
        clock: some Clock<Duration> = ImmediateClock(),
        timeout: Duration? = nil,
        log: Log = .disabled
    ) -> AreaWatchRegistrar {
        AreaWatchRegistrar(
            endpoint: server.baseURL.appending(path: "watch/v1/"),
            signer: signer,
            route: server.makeRoute(),
            timeout: timeout,
            clock: clock,
            now: { now },
            log: log
        )
    }

    /// Registers the watch "saved-1": books and bikes given away in the cover, kind 30402, at most an alert each 15
    /// minutes, for a month.
    static func registerSavedSearch(with registrar: AreaWatchRegistrar) async throws(AreaPostError) {
        try await registrar.register(
            "saved-1",
            cover: cover,
            query: AreaPostQuery(topics: ["books", "bikes"], labels: ["free"]),
            kinds: [30402],
            quietPeriod: .seconds(15 * 60),
            pushPass: pass,
            lifetime: month
        )
    }

    /// The event in `request`'s credential, read as a server reads it: strictly, its ID and signature checked.
    static func credential(of request: RecordedRequest) throws -> Event {
        let header = try #require(request.value(forHTTPHeaderField: "Authorization"))
        #expect(header.hasPrefix("Nostr "))
        return try Event(parsing: try #require(Data(base64Encoded: String(header.dropFirst("Nostr ".count)))))
    }

    // MARK: Registering

    @Test("A registration holds only what a filter needs, then how often to alert, where, and until when")
    func registersOnlyTheFilter() async throws {
        let server = StubServer(responses: [.status(204)])
        let query = AreaPostQuery(
            topics: ["books", "bikes"], labels: ["free"], since: Self.now.addingTimeInterval(-86_400)
        )

        try await Self.registrar(server).register(
            "saved-1",
            cover: Self.cover,
            query: query,
            kinds: [30402],
            quietPeriod: .seconds(15 * 60),
            pushPass: Self.pass,
            lifetime: Self.month
        )

        #expect(server.requests.count == 1)
        let request = try #require(server.requests.first)
        #expect(request.method.rawValue == "PUT")
        #expect(request.url.path() == "/watch/v1/saved-1")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        // Worked out by hand: the cover's cells in its order, the kinds, labels and topics in order, the labels'
        // namespace, the pass in base64, the quiet period in seconds and the expiry 30 days on, in seconds since 1970;
        // nothing of the query's start, which a watch of posts still to come doesn't need.
        #expect(String(bytes: request.body, encoding: .utf8) == """
            {"cells":["tdr1v","tdr1y"],"expires":1802592000,"kinds":[30402],"labelNamespace":"ugc","labels":["free"],\
            "pass":"+/8AAQ==","quietPeriodSeconds":900,"topics":["bikes","books"]}
            """)
    }

    @Test("Each request carries a credential the owner signs, for its URL, its method and its body")
    func authHeaderSigned() async throws {
        let server = StubServer(responses: [.status(204)])

        try await Self.registerSavedSearch(with: Self.registrar(server))

        let request = try #require(server.requests.first)
        let event = try Self.credential(of: request)
        #expect(event.kind.rawValue == 27235)
        #expect(event.author == Self.owner.publicKey)
        #expect(event.createdAt == Self.now)
        // What a server works out from the body it receives: its SHA-256 in lowercase hex.
        let bodyHash = SHA256.hash(data: request.body).map { String(format: "%02x", $0) }.joined()
        #expect(event.tags.map(\.fields) == [
            ["u", request.url.absoluteString], ["method", "PUT"], ["payload", bodyHash]
        ])
    }

    @Test func aSignerThatSaysNoIsUnauthorizedAndNothingIsSent() async throws {
        let server = StubServer(responses: [.status(204)])
        let refusing = FakeSigner(Self.owner, answers: [.refusal])

        await #expect(throws: AreaPostError.unauthorized) {
            try await Self.registerSavedSearch(with: Self.registrar(server, signer: refusing))
        }
        #expect(server.requests.isEmpty)
    }

    // MARK: Unregistering

    @Test func unregisterDeletes() async throws {
        let server = StubServer(responses: [.status(204)])

        try await Self.registrar(server).unregister("saved-1")

        #expect(server.requests.count == 1)
        let request = try #require(server.requests.first)
        #expect(request.method.rawValue == "DELETE")
        #expect(request.url.path() == "/watch/v1/saved-1")
        #expect(request.body.isEmpty)
        let event = try Self.credential(of: request)
        #expect(event.author == Self.owner.publicKey)
        #expect(event.tags.map(\.fields) == [["u", request.url.absoluteString], ["method", "DELETE"]])
    }

    @Test("A watch the matcher no longer has is unregistered already")
    func aWatchAlreadyGoneIsUnregistered() async throws {
        let server = StubServer(responses: [.status(404)])
        try await Self.registrar(server).unregister("saved-1")
        #expect(server.requests.count == 1)
    }

    // MARK: Answers

    /// A matcher's answer to every attempt, and what it means.
    struct Answer: Sendable, CustomTestStringConvertible {
        let testDescription: String
        let response: StubResponse
        let error: AreaPostError
    }

    static let answers = [
        Answer(testDescription: "401 is unauthorized", response: .status(401), error: .unauthorized),
        Answer(testDescription: "403 is refused", response: .status(403), error: .refused),
        Answer(testDescription: "400 is invalid", response: .status(400), error: .invalid(field: nil)),
        Answer(testDescription: "404 is unsupported", response: .status(404), error: .unsupported),
        Answer(testDescription: "413 is too large", response: .status(413), error: .tooLarge),
        Answer(
            testDescription: "429 is rate limited for the wait it asks",
            response: .status(429, headers: ["Retry-After": "120"]),
            error: .rateLimited(retryAfter: .seconds(120))
        ),
        Answer(
            testDescription: "429 with no wait is rate limited",
            response: .status(429),
            error: .rateLimited(retryAfter: nil)
        ),
        Answer(testDescription: "500 is unavailable", response: .status(500), error: .unavailable),
        Answer(testDescription: "418 is unavailable", response: .status(418), error: .unavailable),
        Answer(
            testDescription: "no connection is unavailable",
            response: .failure(.notConnectedToInternet),
            error: .unavailable
        )
    ]

    @Test(arguments: answers)
    func errorsMap(_ answer: Answer) async throws {
        let server = StubServer { _ in answer.response }
        await #expect(throws: answer.error) {
            try await Self.registerSavedSearch(with: Self.registrar(server))
        }
    }

    @Test("Removing a watch reads the matcher's answers as registering does")
    func unregisteringErrorsMapToo() async throws {
        let server = StubServer { _ in .status(401) }
        await #expect(throws: AreaPostError.unauthorized) { try await Self.registrar(server).unregister("saved-1") }
    }

    // MARK: Refused before anything is sent

    /// A registration the registrar refuses itself, and why.
    struct Refusal: Sendable, CustomTestStringConvertible {
        let testDescription: String
        var id = "saved-1"
        var cover = AreaWatchRegistrarTests.cover
        var query = AreaPostQuery(topics: ["bikes"])
        var kinds: Set<Event.Kind> = [30402]
        var quietPeriod = Duration.seconds(15 * 60)
        var pushPass = AreaWatchRegistrarTests.pass
        var lifetime = AreaWatchRegistrarTests.month
        let error: AreaPostError
    }

    static let refusals = [
        Refusal(
            testDescription: "a lifetime past 30 days",
            lifetime: month + .seconds(1),
            error: .invalid(field: "lifetime")
        ),
        Refusal(testDescription: "no lifetime", lifetime: .zero, error: .invalid(field: "lifetime")),
        Refusal(
            testDescription: "a quiet period below none",
            quietPeriod: .seconds(-1),
            error: .invalid(field: "quietPeriod")
        ),
        Refusal(testDescription: "an empty ID", id: "", error: .invalid(field: "id")),
        Refusal(
            testDescription: "an ID over 128 bytes",
            id: String(repeating: "a", count: 129),
            error: .invalid(field: "id")
        ),
        Refusal(testDescription: "an ID a URL's path can't carry", id: "..", error: .invalid(field: "id")),
        Refusal(testDescription: "no kinds, which no post is of", kinds: [], error: .invalid(field: "kinds")),
        Refusal(
            testDescription: "an empty push pass, which reaches no device",
            pushPass: Data(),
            error: .invalid(field: "pushPass")
        ),
        Refusal(testDescription: "everywhere, which no matcher watches", cover: .everywhere, error: .unsupported),
        Refusal(
            testDescription: "the posts of people, which no matcher watches",
            query: AreaPostQuery(authors: Set([PersonID(rawValue: owner.publicKey.npub)].compactMap(\.self))),
            error: .unsupported
        )
    ]

    @Test(arguments: refusals)
    func refusedBeforeAnythingIsSent(_ refusal: Refusal) async throws {
        let server = StubServer(responses: [.status(204)])
        await #expect(throws: refusal.error) {
            try await Self.registrar(server).register(
                refusal.id,
                cover: refusal.cover,
                query: refusal.query,
                kinds: refusal.kinds,
                quietPeriod: refusal.quietPeriod,
                pushPass: refusal.pushPass,
                lifetime: refusal.lifetime
            )
        }
        #expect(server.requests.isEmpty)
    }

    @Test func anIDNoWatchHasIsntSentToBeRemoved() async throws {
        let server = StubServer(responses: [.status(204)])
        await #expect(throws: AreaPostError.invalid(field: "id")) { try await Self.registrar(server).unregister("") }
        #expect(server.requests.isEmpty)
    }

    // MARK: Order

    @Test("A watch's requests reach the matcher in the order they were asked, each once the one before is answered")
    func aWatchsRequestsKeepTheirOrder() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [.status(204).delayed(by: .seconds(5)), .status(204)], clock: clock)
        let registrar = Self.registrar(server, clock: clock, timeout: .seconds(60))

        let registering = Task { try await Self.registerSavedSearch(with: registrar) }
        await server.waitForRequests(count: 1)
        let unregistering = Task { try await registrar.unregister("saved-1") }
        await settle()
        #expect(server.requests.count == 1)

        clock.advance(by: .seconds(5))
        try await registering.value
        try await unregistering.value
        #expect(server.requests.map(\.method.rawValue) == ["PUT", "DELETE"])
    }

    @Test("Another watch's request doesn't wait for this one's answer")
    func anotherWatchsRequestsDontWait() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [.status(204).delayed(by: .seconds(5)), .status(204)], clock: clock)
        let registrar = Self.registrar(server, clock: clock, timeout: .seconds(60))

        let registering = Task { try await Self.registerSavedSearch(with: registrar) }
        await server.waitForRequests(count: 1)
        try await registrar.unregister("saved-2")
        #expect(server.requests.map(\.url.lastPathComponent) == ["saved-1", "saved-2"])

        clock.advance(by: .seconds(5))
        try await registering.value
    }
}
