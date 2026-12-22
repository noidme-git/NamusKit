import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitAPI

/// Every operation in this kit that sends, changes state, makes a decision or fails writes to the log it's given: at
/// the level docs/KITS.md sets, under its type's category, and never with a path, a query, a header, a credential, a
/// body or a host.
///
/// Each test sends to paths and queries that name "alice", with credentials and signatures that hold "s3cr3t", and
/// checks that no message shows them. The tests drive the client and its middleware, routes and budget, so they sit
/// with the organisms; those that drive the middleware on its own sit with the molecules. What no test can bring
/// about is listed in ``LogCoverage/undriven``.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))

    /// The log every type is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// An endpoint whose path and query carry personal data.
    func personal(_ method: HTTPMethod = .get) -> Endpoint<Void> {
        Endpoint(
            method: method,
            path: "people/alice",
            query: [URLQueryItem(name: "email", value: "alice@example.com")],
            headers: ["X-Api-Key": "s3cr3t-key"]
        )
    }

    // MARK: The client

    @Test func aRequestLogsItsRetriesAndItsSuccess() async throws {
        let server = StubServer([.status(503)], otherwise: .status(200))
        try await makeClient(server, log: log).send(personal())
        expectEntry(.warning, "api", "GET attempt 1 failed (APIError.unacceptableStatus 503); retrying in")
        expectEntry(.info, "api", "GET succeeded after 2 attempt(s) in")
        expectNothingPersonal(server)
    }

    @Test func aRequestThatFailsForGoodIsAnError() async throws {
        let server = StubServer(otherwise: .status(404))
        await #expect(throws: APIError.self) { try await makeClient(server, log: log).send(personal()) }
        expectEntry(.error, "api", "GET failed after 1 attempt(s): APIError.unacceptableStatus 404")
        expectNothingPersonal(server)
    }

    @Test func aRequestThatCantBeMadeIsAnError() async throws {
        let server = StubServer()
        await #expect(throws: APIError.self) {
            try await makeClient(server, log: log).send(Endpoint<Void>(path: "alice/../admin"))
        }
        expectEntry(.error, "api", "GET wasn't sent: APIError.invalidURL")
        expectNothingPersonal(server)
    }

    @Test func aCancelledRequestIsADebugLine() async throws {
        let client = APIClient(
            baseURL: StubServer().baseURL,
            route: StalledRoute(),
            retryPolicy: .withoutJitter,
            timeout: nil,
            clock: ImmediateClock(),
            log: log
        )
        let endpoint = personal()
        let sending = Task { try await client.send(endpoint) }
        sending.cancel()
        _ = await sending.result
        expectEntry(.debug, "api", "GET cancelled after 1 attempt(s)")
        #expect(sink.entries.allSatisfy { $0.level == .debug })
    }

    @Test func aWriteRefusedAsTooManyEmptiesTheBudget() async throws {
        let clock = ImmediateClock()
        let server = StubServer([.status(429, headers: ["Retry-After": "2"])], otherwise: .status(201))
        let budget = WriteBudget(burst: 5, refillPerSecond: 1, clock: clock, log: log)
        try await makeClient(server, writeBudget: budget, clock: clock, log: log).send(personal(.post))
        expectEntry(
            .warning,
            "api",
            "POST was refused as one write too many: emptying the write budget, and holding writes for 2.0 seconds"
        )
        expectEntry(.notice, "api.write-budget", "Emptied the budget, and holding every write for 2.0 seconds")
        expectEntry(.warning, "api", "POST attempt 1 failed (APIError.unacceptableStatus 429); retrying in")
        expectEntry(.info, "api", "POST succeeded after 2 attempt(s)")
        expectNothingPersonal(server)
    }

    // MARK: The budget

    @Test func aBudgetLogsTheWritesItLetsGoQueuesAndGivesBack() async throws {
        let clock = ManualClock()
        let budget = WriteBudget(burst: 1, refillPerSecond: 1, clock: clock, log: log)
        try await budget.acquire(.high)
        let waiting = Task { try await budget.acquire(.low) }
        await budget.waitForWaiters(1)
        let cancelled = Task { try await budget.acquire(.normal) }
        await budget.waitForWaiters(2)
        cancelled.cancel()
        _ = await cancelled.result
        await budget.refund()
        try await waiting.value
        await budget.exhaust()
        await budget.exhaust(for: .seconds(5))
        await budget.refund()

        let category = "api.write-budget"
        expectEntry(.debug, category, "A high write joined the queue: 1 waiting")
        expectEntry(.debug, category, "Let a high write go: 0 left")
        expectEntry(.debug, category, "A low write joined the queue: 1 waiting")
        expectEntry(.debug, category, "A normal write joined the queue: 2 waiting")
        expectEntry(.debug, category, "A normal write was cancelled before it could go")
        expectEntry(.debug, category, "Gave back a write that never left: 1 left")
        expectEntry(.debug, category, "Let a low write go: 0 left")
        expectEntry(.info, category, "Emptied the budget")
        expectEntry(.notice, category, "Emptied the budget, and holding every write for 5.0 seconds")
        expectEntry(.debug, category, "Kept a write that never left: writes are held")
        #expect(sink.entries.allSatisfy { $0.category == category })
        // An app emptying the budget is an action, holding writes a fallback; the rest is the budget's own state.
        #expect(sink.entries.filter { !$0.message.hasPrefix("Emptied") }.allSatisfy { $0.level == .debug })
    }

    // MARK: Middleware

    @Test func anAuthorizationLogsARefusalAndItsRenewal() async throws {
        let server = StubServer([.status(401)], otherwise: .status(200))
        let authorization = AuthorizationMiddleware.bearer(
            token: { "s3cr3t-alice" },
            renew: { "s3cr3t-alice-renewed" },
            log: log
        )
        try await makeClient(server, middleware: [authorization], log: log).send(personal())

        let category = "api.authorization"
        expectEntry(
            .warning,
            category,
            "The server refused the credential: sending the request once more with a newer one"
        )
        expectEntry(.info, category, "Renewing the credential")
        expectEntry(.info, category, "Renewed the credential, for 1 waiting request(s)")
        expectNothingPersonal(server)
    }

    @Test func anAuthorizationLogsWhatItCantRenewOrGet() async throws {
        let refused = StubServer(otherwise: .status(401))
        let failingRenewal = AuthorizationMiddleware(
            credential: { "s3cr3t-alice" },
            renew: { throw TestFailure() },
            log: log
        )
        await #expect(throws: APIError.self) {
            try await makeClient(refused, retryPolicy: .never, middleware: [failingRenewal]).send(personal())
        }
        let noRenewal = AuthorizationMiddleware(credential: { "s3cr3t-alice" }, log: log)
        await #expect(throws: APIError.self) {
            try await makeClient(refused, retryPolicy: .never, middleware: [noRenewal]).send(personal())
        }
        let givesNothing = AuthorizationMiddleware(credential: { "s3cr3t-alice" }, renew: { nil }, log: log)
        await #expect(throws: APIError.self) {
            try await makeClient(refused, retryPolicy: .never, middleware: [givesNothing]).send(personal())
        }
        let unavailable = AuthorizationMiddleware(credential: { throw TestFailure() }, log: log)
        await #expect(throws: APIError.self) {
            try await makeClient(refused, retryPolicy: .never, middleware: [unavailable]).send(personal())
        }
        let anonymous = AuthorizationMiddleware(credential: { nil }, log: log)
        try await makeClient(StubServer(), middleware: [anonymous]).send(personal())

        let category = "api.authorization"
        expectEntry(.error, category, "Couldn't renew the credential, for 1 waiting request(s): TestFailure")
        expectEntry(.error, category, "Couldn't get a newer credential: TestFailure")
        expectEntry(
            .debug,
            category,
            "The server refused the credential, and there's no way to renew it: keeping the 401"
        )
        expectEntry(.notice, category, "Renewing gave no credential: keeping the 401")
        expectEntry(.error, category, "Couldn't get the credential in use: TestFailure")
        expectEntry(.debug, category, "No credential in use: sending the request without one")
        expectNothingPersonal(refused)
    }

    @Test func aSigningMiddlewareLogsWhatItSignsAndWhatItCant() async throws {
        let server = StubServer()
        let signing = SigningMiddleware(sign: { _ in ["X-Signature": "s3cr3t-signature"] }, log: log)
        try await makeClient(server, middleware: [signing]).send(personal())
        let failing = SigningMiddleware(sign: { _ in throw TestFailure() }, log: log)
        await #expect(throws: APIError.self) {
            try await makeClient(server, retryPolicy: .never, middleware: [failing]).send(personal())
        }
        expectEntry(.debug, "api.signing", "Signed the request with 1 header field(s)")
        expectEntry(.error, "api.signing", "Couldn't sign the request: TestFailure")
        expectNothingPersonal(server)
    }

    // MARK: Routes and redirects

    @Test func aSwitchableRouteLogsTheRouteRequestsTakeWhenItChanges() async throws {
        let server = StubServer()
        let isPrivate = Flag(false)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: server.baseURL.appending(path: "people/alice"))
        let route = SwitchableRoute(
            direct: server.route(),
            private: FakePrivateRoute(session),
            isPrivate: { isPrivate.value },
            log: log
        )
        _ = try await route.session(for: request)
        _ = try await route.session(for: request)
        isPrivate.set(true)
        _ = try await route.session(for: request)
        let unready = SwitchableRoute(
            direct: server.route(),
            private: FakePrivateRoute(nil),
            isPrivate: { isPrivate.value },
            log: log
        )
        await #expect(throws: APIError.self) { _ = try await unready.session(for: request) }

        let category = "api.route"
        #expect(sink.entries.map(Written.init) == [
            Written(.notice, category, "Requests take the direct route"),
            Written(.notice, category, "Requests take the private route"),
            Written(.notice, category, "Requests take the private route"),
            Written(
                .debug,
                category,
                "The private route has no session (APIError.routeUnavailable); not falling back to the direct route"
            )
        ])
        expectNothingPersonal(server)
    }

    @Test func redirectsLogWhatTheyFollowAndWhatTheyDont() async throws {
        let elsewhere = StubServer()
        let server = StubServer([.redirect(location: elsewhere.baseURL.appending(path: "alice"))])
        server.queue(.redirect(location: server.baseURL.appending(path: "alice")))
        let client = makeClient(server, middleware: [AuthorizationMiddleware.bearer { "s3cr3t-alice" }], log: log)
        try await client.send(personal())
        try await client.send(personal())

        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let source = server.baseURL.appending(path: "alice")
        let response = try #require(HTTPURLResponse(url: source, statusCode: 301, httpVersion: nil, headerFields: [:]))
        var downgrade = URLRequest(url: try #require(URL(string: "http://\(server.host)/alice")))
        downgrade.setValue("Bearer s3cr3t-alice", forHTTPHeaderField: "Authorization")
        let followed = await RedirectGuard(log: log).urlSession(
            session,
            task: session.dataTask(with: source),
            willPerformHTTPRedirection: response,
            newRequest: downgrade
        )
        #expect(followed == nil)
        var nowhere = URLRequest(url: source)
        nowhere.url = nil
        let followedNowhere = await RedirectGuard(log: log).urlSession(
            session,
            task: session.dataTask(with: source),
            willPerformHTTPRedirection: response,
            newRequest: nowhere
        )
        #expect(followedNowhere == nil)
        var carrying = URLRequest(url: elsewhere.baseURL.appending(path: "alice"))
        carrying.httpBody = Data("token=s3cr3t-alice".utf8)
        let followedCarrying = await RedirectGuard(log: log).urlSession(
            session,
            task: session.dataTask(with: source),
            willPerformHTTPRedirection: try #require(
                HTTPURLResponse(url: source, statusCode: 307, httpVersion: nil, headerFields: [:])
            ),
            newRequest: carrying
        )
        #expect(followedCarrying == nil)

        let category = "api.redirects"
        expectEntry(.notice, category, "Followed a 302 redirect to another origin, leaving")
        expectEntry(.debug, category, "Followed a 302 redirect within its origin")
        expectEntry(.warning, category, "Didn't follow a 301 redirect from https to another scheme")
        expectEntry(.warning, category, "Didn't follow a 301 redirect without a URL")
        expectEntry(.warning, category, "Didn't follow a 307 redirect that takes the body to another origin")
        expectNothingPersonal(server, elsewhere)
    }
}

// MARK: - Changes of route

extension LogCoverageTests {
    @Test func aSwitchableRouteLogsTheChangesItSignals() async throws {
        let server = StubServer()
        let isPrivate = Flag(false)
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let request = URLRequest(url: server.baseURL.appending(path: "people/alice"))
        let route = SwitchableRoute(
            direct: server.route(),
            private: FakePrivateRoute(session),
            isPrivate: { isPrivate.value },
            log: log
        )
        _ = try await route.session(for: request)
        isPrivate.set(true)
        await route.apply()
        _ = try await route.session(for: request)
        isPrivate.set(false)
        await route.apply()

        let category = "api.route"
        #expect(sink.entries.map(Written.init) == [
            Written(.notice, category, "Requests take the direct route"),
            Written(.notice, category, "The switch changed: sockets leave the direct route"),
            Written(.notice, category, "Requests take the private route"),
            Written(.notice, category, "The switch changed: sockets leave the private route")
        ])
        expectNothingPersonal(server)
    }
}

// MARK: - Helpers

extension LogCoverageTests {
    /// One entry as a test expects it.
    struct Written: Equatable, CustomStringConvertible {
        let level: LogLevel
        let category: String
        let message: String

        init(_ level: LogLevel, _ category: String, _ message: String) {
            self.level = level
            self.category = category
            self.message = message
        }

        init(_ entry: LogEntry) {
            self.init(entry.level, entry.category, entry.message)
        }

        var description: String {
            "\(level) \(category) \(message)"
        }
    }

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects the test to have logged, every entry to be under one of the kit's categories, and no message to show
    /// a path, a query, a header, a credential or the servers' hosts.
    func expectNothingPersonal(_ servers: StubServer..., sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        let hidden = ["alice", "people", "example.com", "s3cr3t", "Bearer", "X-Api-Key"] + servers.map(\.host)
        let categories = LogCoverage.allCategories
        for entry in entries {
            #expect(categories.contains(entry.category), "\(entry.category)", sourceLocation: sourceLocation)
            for text in hidden {
                #expect(entry.message.contains(text) == false, "\(entry.message)", sourceLocation: sourceLocation)
            }
        }
    }
}
