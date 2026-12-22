import Foundation
import NamusKitCoreTesting
import Testing
@testable import NamusKitAPI

/// Pacing writes with a budget: which requests wait, what takes a write, and what gives one back.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientPacingTests {
    /// A budget of one write that refills once a second, on `clock`.
    func oneWrite(on clock: some Clock<Duration>) -> WriteBudget {
        WriteBudget(burst: 1, refillPerSecond: 1, clock: clock)
    }

    // MARK: What waits

    @Test func writesWaitForTheBudgetAndReadsDont() async throws {
        let clock = ImmediateClock()
        let server = StubServer(otherwise: .status(200))
        let client = makeClient(server, writeBudget: oneWrite(on: clock), clock: clock)
        try await client.send(Endpoint<Void>(path: "a"))
        try await client.send(Endpoint<Void>(path: "b"))
        #expect(clock.sleeps.isEmpty)
        try await client.send(Endpoint<Void>(method: .post, path: "c"))
        try await client.send(Endpoint<Void>(method: .post, path: "d"), priority: .high)
        #expect(clock.sleeps.map(milliseconds) == [1_000])
        #expect(server.requests.count == 4)
    }

    @Test func aPostThatOnlyReadsDoesntWaitForTheBudget() async throws {
        let clock = ImmediateClock()
        let server = StubServer(otherwise: .status(200))
        let client = makeClient(server, writeBudget: oneWrite(on: clock), clock: clock)
        var search = Endpoint<Void>(method: .post, path: "search")
        search.isWrite = false
        try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        try await client.send(search)
        try await client.send(search)
        #expect(clock.sleeps.isEmpty)
        #expect(server.requests.count == 3)
    }

    @Test func cancellingWhileWaitingForTheBudgetSendsNothing() async throws {
        let clock = ManualClock()
        let server = StubServer(otherwise: .status(201))
        let budget = oneWrite(on: clock)
        let client = makeClient(server, writeBudget: budget, clock: clock)
        try await client.send(Endpoint<Void>(method: .post, path: "first"))
        let waiting = Task { try await client.send(Endpoint<Void>(method: .post, path: "second")) }
        await budget.waitForWaiters(1)
        waiting.cancel()
        let error = await #expect(throws: APIError.self) {
            try await waiting.value
        }
        #expect(error?.kind == .cancelled)
        #expect(server.requests.count == 1)
    }

    // MARK: What takes a write

    @Test func aResendWithARenewedCredentialTakesAWriteOfItsOwn() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(401)], otherwise: .status(201))
        let tokens = TokenStore("old")
        let budget = oneWrite(on: clock)
        let client = makeClient(server, middleware: [tokens.middleware()], writeBudget: budget, clock: clock)
        try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        #expect(server.requests.map { $0.header("Authorization") } == ["Bearer old", "Bearer token-1"])
        #expect(clock.sleeps.map(milliseconds) == [1_000])
    }

    @Test func tooManyRequestsEmptiesTheBudgetForItsRetryAfter() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(429, headers: ["Retry-After": "2"])], otherwise: .status(201))
        let budget = WriteBudget(burst: 5, refillPerSecond: 1, clock: clock)
        let client = makeClient(server, writeBudget: budget, clock: clock)
        try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        // The retry waits out the Retry-After, then for the emptied budget to refill one write.
        #expect(clock.sleeps.map(milliseconds) == [2_000, 1_000])
        #expect(server.requests.count == 2)
    }

    @Test func aRetryAfterLongerThanAllowedFailsAtOnceAndHoldsWritesOnlyForTheLongestAllowed() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(429, headers: ["Retry-After": "3600"])], otherwise: .status(201))
        let budget = WriteBudget(burst: 5, refillPerSecond: 1, clock: clock)
        let policy = RetryPolicy(backoff: RetryPolicy.withoutJitter.backoff, maximumRetryAfter: .seconds(60))
        let client = makeClient(server, retryPolicy: policy, writeBudget: budget, clock: clock)
        let error = await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        }
        #expect(error?.kind == .unacceptableStatus(429))
        #expect(error?.retryAfter == .seconds(3_600))
        #expect(clock.sleeps.isEmpty)
        try await client.send(Endpoint<Void>(method: .post, path: "messages"))
        #expect(clock.sleeps.map(milliseconds) == [60_000, 1_000])
        #expect(server.requests.count == 2)
    }

    // MARK: What gives a write back

    @Test func aWriteWhoseRouteWasntReadyIsGivenBack() async throws {
        let clock = ImmediateClock()
        let budget = oneWrite(on: clock)
        let server = StubServer(otherwise: .status(201))
        let unready = APIClient(
            baseURL: server.baseURL,
            route: FakeRoute(nil),
            retryPolicy: .never,
            timeout: nil,
            writeBudget: budget,
            clock: clock
        )
        await #expect(throws: APIError.self) {
            try await unready.send(Endpoint<Void>(method: .post, path: "a"))
        }
        try await makeClient(server, writeBudget: budget, clock: clock).send(Endpoint<Void>(method: .post, path: "b"))
        #expect(clock.sleeps.isEmpty)
        #expect(server.requests.count == 1)
    }

    @Test func aWriteWhoseCredentialFailedIsGivenBack() async throws {
        let clock = ImmediateClock()
        let budget = oneWrite(on: clock)
        let server = StubServer(otherwise: .status(201))
        let failing = AuthorizationMiddleware.bearer { throw TestFailure() }
        let client = makeClient(server, retryPolicy: .never, middleware: [failing], writeBudget: budget, clock: clock)
        await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "a"))
        }
        try await makeClient(server, writeBudget: budget, clock: clock).send(Endpoint<Void>(method: .post, path: "b"))
        #expect(clock.sleeps.isEmpty)
        #expect(server.requests.count == 1)
    }

    @Test func aWriteThatFoundNoConnectionIsGivenBack() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.failure(.cannotConnectToHost)], otherwise: .status(201))
        let client = makeClient(server, retryPolicy: .never, writeBudget: oneWrite(on: clock), clock: clock)
        await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "a"))
        }
        try await client.send(Endpoint<Void>(method: .post, path: "b"))
        #expect(clock.sleeps.isEmpty)
    }

    @Test(arguments: [StubReply.status(503), .failure(.networkConnectionLost)])
    func aWriteTheServerMayHaveSeenKeepsItsWrite(reply: StubReply) async throws {
        let clock = ImmediateClock()
        let server = StubServer([reply], otherwise: .status(201))
        let client = makeClient(server, retryPolicy: .never, writeBudget: oneWrite(on: clock), clock: clock)
        await #expect(throws: APIError.self) {
            try await client.send(Endpoint<Void>(method: .post, path: "a"))
        }
        try await client.send(Endpoint<Void>(method: .post, path: "b"))
        #expect(clock.sleeps.map(milliseconds) == [1_000])
    }
}
