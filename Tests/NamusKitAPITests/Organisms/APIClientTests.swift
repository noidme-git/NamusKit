import Foundation
import NamusKitCore
import Testing
@testable import NamusKitAPI

/// Sending requests, reading answers, routes, middleware and logs.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientTests {
    @Test func aGetIsSentAndItsAnswerDecoded() async throws {
        let server = StubServer([.status(200, headers: ["Content-Type": "application/json"], body: profileJSON)])
        let profile = try await makeClient(server).send(.profile(id: "42"))
        #expect(profile == Profile(id: "42", name: "Zoë"))
        let request = try #require(server.requests.first)
        #expect(request.method == "GET")
        #expect(request.url.absoluteString == "https://\(server.host)/v1/profiles/42")
    }

    @Test func aPostSendsItsBodyAndQuery() async throws {
        let server = StubServer([.status(201)])
        let profile = Profile(id: "7", name: "Ana")
        let endpoint = Endpoint<Void>(
            method: .post,
            path: "profiles",
            query: [URLQueryItem(name: "notify", value: "a+b")],
            body: .json(profile)
        )
        try await makeClient(server).send(endpoint)
        let request = try #require(server.requests.first)
        #expect(request.method == "POST")
        #expect(request.url.query(percentEncoded: true) == "notify=a%2Bb")
        #expect(request.header("Content-Type") == "application/json")
        #expect(try JSONDecoder().decode(Profile.self, from: request.body) == profile)
    }

    @Test func anErrorStatusFailsWithTheServersAnswer() async throws {
        let server = StubServer([.status(404, body: Data("no such profile".utf8))])
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(.profile(id: "missing"))
        }
        guard case .unacceptableStatus(let response, let body)? = error else {
            Issue.record("Expected an unacceptable status, got \(String(describing: error))")
            return
        }
        #expect(response.statusCode == 404)
        #expect(body == Data("no such profile".utf8))
        #expect(server.requests.count == 1)
    }

    @Test func anAnswerThatIsntTheResponseFailsWithoutARetry() async throws {
        let server = StubServer(otherwise: .status(200, body: Data("<html>".utf8)))
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(.profile(id: "42"))
        }
        #expect(error?.kind == .decodingFailed)
        #expect(server.requests.count == 1)
    }

    @Test func aBodyThatCantBeEncodedSendsNothing() async throws {
        let server = StubServer()
        let client = makeClient(server)
        let endpoint = Endpoint<Void>(method: .post, path: "readings", body: .json(["value": Double.nan]))
        let error = await #expect(throws: APIError.self) {
            try await client.send(endpoint)
        }
        #expect(error?.kind == .encodingFailed)
        #expect(server.requests.isEmpty)
    }

    @Test func aRouteThatIsntReadySendsNothingAndIsntRetried() async throws {
        let server = StubServer()
        let route = FakeRoute(nil)
        let client = APIClient(baseURL: server.baseURL, route: route, timeout: nil, clock: ImmediateClock())
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(path: "ping"))
        }
        #expect(error?.kind == .routeUnavailable)
        #expect(route.asked.value == 1)
        #expect(server.requests.isEmpty)
    }

    @Test func middlewareRunsInOrderForEveryAttempt() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        let log = Recorder<String>()
        let middleware = [TaggingMiddleware(name: "outer", log: log), TaggingMiddleware(name: "inner", log: log)]
        try await makeClient(server, middleware: middleware).send(Endpoint<Void>(path: "ping"))
        #expect(log.all == ["outer", "inner", "outer", "inner"])
        #expect(server.requests.map { $0.header("X-Seen-By") } == ["outer,inner", "outer,inner"])
    }

    @Test func everyAttemptGetsAFreshCredential() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        let fetches = Counter()
        let authorization = AuthorizationMiddleware.bearer { "token-\(fetches.increment())" }
        try await makeClient(server, middleware: [authorization]).send(Endpoint<Void>(path: "ping"))
        #expect(server.requests.map { $0.header("Authorization") } == ["Bearer token-1", "Bearer token-2"])
    }

    @Test func aMissingCredentialSendsNothing() async throws {
        let server = StubServer()
        let client = makeClient(server, middleware: [AuthorizationMiddleware.bearer { throw TestFailure() }])
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(path: "ping"))
        }
        #expect(error?.kind == .credentialUnavailable)
        #expect(server.requests.isEmpty)
    }

    @Test func aRefusedCredentialIsRenewedAndTheRequestSentAgain() async throws {
        let server = StubServer([.status(401)], otherwise: .status(200))
        let tokens = TokenStore("old")
        try await makeClient(server, middleware: [tokens.middleware()]).send(Endpoint<Void>(path: "ping"))
        #expect(server.requests.map { $0.header("Authorization") } == ["Bearer old", "Bearer token-1"])
        #expect(tokens.renewals.all == ["token-1"])
    }

    @Test func logsNeverCarryThePathQueryOrCredentials() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        let sink = InMemoryLogSink()
        let authorization = AuthorizationMiddleware.bearer { "s3cr3t-token" }
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let client = makeClient(server, middleware: [authorization], log: log)
        let query = [URLQueryItem(name: "email", value: "someone@example.com")]
        try await client.send(Endpoint<Void>(path: "people/someone", query: query))
        let messages = sink.entries.map(\.message)
        #expect(messages.count == 2)
        for secret in ["people", "someone", "example.com", "s3cr3t", server.host] {
            #expect(messages.allSatisfy { $0.contains(secret) == false }, "A log carried \(secret)")
        }
    }

    @Test func theClientLogsThroughTheAppsLogUnderItsOwnCategory() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        let sink = InMemoryLogSink()
        let date = Date(timeIntervalSince1970: 1_000_000)
        let log = Log(category: "app", sink: sink, minimumLevel: .info, now: { date })
        try await makeClient(server, log: log).send(Endpoint<Void>(path: "ping"))
        // The retry is written at info; the success after it, at debug, is below the log's minimum level.
        let entries = sink.entries
        #expect(entries.map(\.level) == [.info])
        #expect(entries.allSatisfy { $0.category == "api" && $0.date == date })
        #expect(entries.first?.message.hasPrefix("GET attempt 1 failed (APIError.unacceptableStatus 503)") == true)
    }
}

/// Which failures are sent again, and how long the client waits first.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientRetryTests {
    @Test func aFailureLikelyToPassIsRetriedWithGrowingWaits() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(503), .status(502)], otherwise: .status(200, body: profileJSON))
        _ = try await makeClient(server, clock: clock).send(.profile(id: "42"))
        #expect(server.requests.count == 3)
        #expect(clock.sleeps.map(milliseconds) == [500, 1_000])
    }

    @Test func aRetryAfterIsHonoured() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(429, headers: ["Retry-After": "7"])], otherwise: .status(204))
        try await makeClient(server, clock: clock).send(Endpoint<Void>(path: "ping"))
        #expect(clock.sleeps.map(milliseconds) == [7_000])
        #expect(server.requests.count == 2)
    }

    @Test func afterTheLastAttemptItsFailureIsThrown() async throws {
        let server = StubServer([.status(503), .status(502)], otherwise: .status(504))
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(path: "ping"))
        }
        #expect(error?.kind == .unacceptableStatus(504))
        #expect(server.requests.count == 3)
    }

    @Test func aPostIsntRetriedWhenTheServerMayHaveActedOnIt() async throws {
        let server = StubServer([.status(503)], otherwise: .status(201))
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        }
        #expect(error?.kind == .unacceptableStatus(503))
        #expect(server.requests.count == 1)
    }

    @Test func aPostIsRetriedAfterTooManyRequests() async throws {
        let server = StubServer([.status(429)], otherwise: .status(201))
        try await makeClient(server).send(Endpoint<Void>(method: .post, path: "messages"))
        #expect(server.requests.count == 2)
    }

    @Test func aPostIsRetriedWhenNoConnectionCameUp() async throws {
        let server = StubServer([.failure(.cannotConnectToHost)], otherwise: .status(201))
        try await makeClient(server).send(Endpoint<Void>(method: .post, path: "messages"))
        #expect(server.requests.count == 2)
    }

    @Test func aTimedOutGetIsRetriedAndATimedOutPostIsnt() async throws {
        let reads = StubServer([.failure(.timedOut)], otherwise: .status(200))
        try await makeClient(reads).send(Endpoint<Void>(path: "ping"))
        #expect(reads.requests.count == 2)
        let writes = StubServer([.failure(.timedOut)], otherwise: .status(201))
        let client = makeClient(writes)
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        }
        #expect(error?.kind == .timedOut)
        #expect(writes.requests.count == 1)
    }

    @Test func aPostIsntRetriedAfterTheConnectionDropped() async throws {
        let server = StubServer([.failure(.networkConnectionLost)], otherwise: .status(201))
        let client = makeClient(server)
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        }
        #expect(error?.kind == .connectionFailed(.networkConnectionLost))
        #expect(server.requests.count == 1)
    }

    @Test func aPostTheServerDeduplicatesIsRetriedLikeAGet() async throws {
        let server = StubServer([.status(503)], otherwise: .status(201))
        var endpoint = Endpoint<Void>(method: .post, path: "messages", headers: ["Idempotency-Key": "k1"])
        endpoint.isIdempotent = true
        try await makeClient(server).send(endpoint)
        #expect(server.requests.map { $0.header("Idempotency-Key") } == ["k1", "k1"])
    }

    @Test func anEndpointsOwnPolicyWins() async throws {
        let server = StubServer(otherwise: .status(503))
        let client = makeClient(server)
        var endpoint = Endpoint<Void>(path: "ping")
        endpoint.retryPolicy = .never
        let sentOnce = endpoint
        await #expect(throws: APIError.self) {
            try await client.send(sentOnce)
        }
        #expect(server.requests.count == 1)
    }

    @Test func theBodyIsEncodedOnceForAllAttempts() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        let encodings = Counter()
        let body = RequestBody(contentType: "text/plain") {
            encodings.increment()
            return Data("v".utf8)
        }
        try await makeClient(server).send(Endpoint<Void>(method: .put, path: "items/1", body: body))
        #expect(server.requests.count == 2)
        #expect(server.requests.allSatisfy { $0.body == Data("v".utf8) })
        #expect(encodings.value == 1)
    }
}

/// Timeouts and cancelling.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientTimingTests {
    @Test func aSlowAnswerTimesOut() async throws {
        let clock = ManualClock()
        let server = StubServer(otherwise: .hang)
        let client = makeClient(server, retryPolicy: .never, timeout: .seconds(5), clock: clock)
        let sending = Task { try await client.send(Endpoint<Void>(path: "slow")) }
        await server.waitForRequests(1)
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .timedOut)
    }

    @Test func waitingForTheRouteCountsAgainstTheTimeout() async throws {
        let clock = ManualClock()
        let client = APIClient(
            baseURL: try #require(URL(string: "https://api.example.com/v1/")),
            route: StalledRoute(),
            retryPolicy: .never,
            timeout: .seconds(5),
            clock: clock
        )
        let sending = Task { try await client.send(Endpoint<Void>(path: "ping")) }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .timedOut)
    }

    @Test func anEndpointsOwnTimeoutWins() async throws {
        let clock = ManualClock()
        let server = StubServer(otherwise: .hang)
        let client = makeClient(server, retryPolicy: .never, timeout: .seconds(60), clock: clock)
        var endpoint = Endpoint<Void>(path: "slow")
        endpoint.timeout = .seconds(2)
        let sending = Task { [endpoint] in try await client.send(endpoint) }
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(2))
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .timedOut)
    }

    @Test func aRequestWaitingForARenewalTimesOutOnTime() async throws {
        let clock = ManualClock()
        let server = StubServer([.status(401)], otherwise: .status(200))
        let tokens = TokenStore("old")
        let gate = Gate()
        let authorization = tokens.middleware(holdingRenewalsAt: gate)
        let renewal = try #require(authorization.renewal)
        let client = makeClient(
            server,
            retryPolicy: .never,
            timeout: .seconds(5),
            middleware: [authorization],
            clock: clock
        )
        let sending = Task { try await client.send(Endpoint<Void>(path: "ping")) }
        await renewal.waitForWaiters(1)
        await clock.waitForSleepers(1)
        clock.advance(by: .seconds(5))
        // The renewal is still held, so the send can only have ended at its deadline.
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .timedOut)
        gate.open()
        await tokens.renewals.waitForCount(1)
        #expect(server.requests.map { $0.header("Authorization") } == ["Bearer old"])
    }

    @Test func cancellingARequestWaitingForARenewalStopsIt() async throws {
        let server = StubServer([.status(401)], otherwise: .status(200))
        let tokens = TokenStore("old")
        let gate = Gate()
        let authorization = tokens.middleware(holdingRenewalsAt: gate)
        let renewal = try #require(authorization.renewal)
        let client = makeClient(server, middleware: [authorization])
        let sending = Task { try await client.send(Endpoint<Void>(path: "ping")) }
        await renewal.waitForWaiters(1)
        sending.cancel()
        // The renewal is still held, so the send can only have ended by being cancelled.
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .cancelled)
        gate.open()
        await tokens.renewals.waitForCount(1)
        #expect(server.requests.count == 1)
    }

    @Test func cancellingARequestInFlightStopsIt() async throws {
        let server = StubServer(otherwise: .hang)
        let client = makeClient(server)
        let sending = Task { try await client.send(Endpoint<Void>(path: "slow")) }
        await server.waitForRequests(1)
        sending.cancel()
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .cancelled)
    }

    @Test func cancellingDuringAWaitEndsTheRetries() async throws {
        let clock = ManualClock()
        let server = StubServer(otherwise: .status(503))
        let client = makeClient(server, clock: clock)
        let sending = Task { try await client.send(Endpoint<Void>(path: "ping")) }
        await server.waitForRequests(1)
        await clock.waitForSleepers(1)
        sending.cancel()
        let error = await #expect(throws: APIError.self) {
            try await sending.value
        }
        #expect(error?.kind == .cancelled)
        #expect(server.requests.count == 1)
    }
}
