import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitTesting
import Testing

@Suite(.timeLimit(.minutes(1))) struct StubServerTests {
    @Test func queuedResponsesAnswerRequestsInOrderThenNotFound() async throws {
        let server = StubServer(responses: [.text("first"), .status(201, body: Data("second".utf8))])
        let session = server.makeSession()
        let url = server.baseURL.appending(path: "items")

        let (first, firstResponse) = try await session.data(from: url)
        let (second, secondResponse) = try await session.data(from: url)
        let (_, third) = try await session.data(from: url)

        #expect(String(bytes: first, encoding: .utf8) == "first")
        #expect(statusCode(of: firstResponse) == 200)
        #expect(String(bytes: second, encoding: .utf8) == "second")
        #expect(statusCode(of: secondResponse) == 201)
        #expect(statusCode(of: third) == 404)
    }

    @Test func theFallbackAnswersOnceTheQueueRunsOut() async throws {
        let server = StubServer { request in
            request.url.path() == "/ping" ? .text("pong") : .status(400)
        }
        let session = server.makeSession()

        let (pong, _) = try await session.data(from: server.baseURL.appending(path: "ping"))
        let (_, other) = try await session.data(from: server.baseURL.appending(path: "other"))

        #expect(String(bytes: pong, encoding: .utf8) == "pong")
        #expect(statusCode(of: other) == 400)
    }

    @Test func enqueuedResponsesComeAfterTheOnesStillQueued() async throws {
        let server = StubServer(responses: [.status(202)])
        server.enqueue(.status(203))
        let session = server.makeSession()

        let (_, first) = try await session.data(from: server.baseURL)
        let (_, second) = try await session.data(from: server.baseURL)

        #expect(statusCode(of: first) == 202)
        #expect(statusCode(of: second) == 203)
    }

    @Test func everyRequestIsRecordedWithItsMethodURLHeadersAndBody() async throws {
        let server = StubServer(responses: [.status(204)])
        var request = URLRequest(url: server.baseURL.appending(path: "notes").appending(queryItems: [
            URLQueryItem(name: "draft", value: "true")
        ]))
        request.httpMethod = "POST"
        request.setValue("Bearer token", forHTTPHeaderField: "Authorization")
        request.httpBody = Data(#"{"text":"hello"}"#.utf8)

        _ = try await server.makeSession().data(for: request)

        let recorded = try #require(server.requests.first)
        #expect(server.requests.count == 1)
        #expect(recorded.method == .post)
        #expect(recorded.url.path() == "/notes")
        #expect(recorded.url.query() == "draft=true")
        #expect(recorded.value(forHTTPHeaderField: "authorization") == "Bearer token")
        #expect(recorded.headers["Authorization"] == "Bearer token")
        #expect(recorded.value(forHTTPHeaderField: "X-Missing") == nil)
        #expect(recorded.body == Data(#"{"text":"hello"}"#.utf8))
    }

    @Test func aJSONResponseEncodesItsValueAndSaysItsContentType() async throws {
        let profile = Profile(id: "7", name: "Zoë")
        let server = StubServer(responses: [
            try .json(profile, status: 201),
            try .json(profile, headers: ["content-type": "application/problem+json"])
        ])
        let session = server.makeSession()

        let (data, response) = try await session.data(from: server.baseURL)
        let (_, overridden) = try await session.data(from: server.baseURL)

        #expect(try JSONDecoder().decode(Profile.self, from: data) == profile)
        #expect(statusCode(of: response) == 201)
        #expect((response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type") == "application/json")
        let overriddenType = (overridden as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")
        #expect(overriddenType == "application/problem+json")
    }

    @Test func aTextResponseIsUTF8() async throws {
        let server = StubServer(responses: [.text("héllo 👋", status: 500)])
        let (data, response) = try await server.makeSession().data(from: server.baseURL)
        #expect(String(bytes: data, encoding: .utf8) == "héllo 👋")
        #expect(statusCode(of: response) == 500)
        let contentType = (response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Content-Type")
        #expect(contentType == "text/plain; charset=utf-8")
    }

    @Test func aFailureFailsTheRequestAsTheNetworkWould() async {
        let server = StubServer(responses: [.failure(.notConnectedToInternet)])
        let session = server.makeSession()
        let code = await urlErrorCode { _ = try await session.data(from: server.baseURL) }
        #expect(code == .notConnectedToInternet)
        #expect(server.requests.count == 1)
    }

    @Test func aRequestToAHostNoServerHasNeverLeavesTheProcess() async throws {
        let server = StubServer()
        let session = server.makeSession()
        let url = try #require(URL(string: "https://example.com/"))
        let code = await urlErrorCode { _ = try await session.data(from: url) }
        #expect(code == .cannotFindHost)
        #expect(server.requests.isEmpty)
    }

    @Test func aReleasedServerIsNoLongerReachable() async {
        var server: StubServer? = StubServer(responses: [.status(200)])
        let url = server?.baseURL ?? URL(filePath: "/")
        let session = server?.makeSession() ?? URLSession(configuration: .ephemeral)
        server = nil

        let code = await urlErrorCode { _ = try await session.data(from: url) }
        #expect(code == .cannotFindHost)
    }

    @Test func serversDontShareRequestsOrResponses() async throws {
        let first = StubServer(responses: [.text("one")])
        let second = StubServer(responses: [.text("two")])
        #expect(first.host != second.host)

        let (fromSecond, _) = try await second.makeSession().data(from: second.baseURL)

        #expect(String(bytes: fromSecond, encoding: .utf8) == "two")
        #expect(first.requests.isEmpty)
        #expect(second.requests.count == 1)
    }

    @Test func aRedirectIsFollowedToAnotherServer() async throws {
        let target = StubServer(responses: [.text("moved here")])
        let origin = StubServer(responses: [.redirect(to: target.baseURL.appending(path: "new"), status: 301)])

        let (data, response) = try await origin.makeSession().data(from: origin.baseURL.appending(path: "old"))

        #expect(String(bytes: data, encoding: .utf8) == "moved here")
        #expect(response.url?.host() == target.host)
        #expect(origin.requests.map { $0.url.path() } == ["/old"])
        #expect(target.requests.map { $0.url.path() } == ["/new"])
    }

    @Test func aSeeOtherRedirectTurnsAPostIntoAGetWithoutABody() async throws {
        let target = StubServer(responses: [.status(200)])
        let origin = StubServer(responses: [.redirect(to: target.baseURL, status: 303)])
        var request = URLRequest(url: origin.baseURL)
        request.httpMethod = "POST"
        request.setValue("text/plain", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data("form".utf8)

        _ = try await origin.makeSession().data(for: request)

        let followed = try #require(target.requests.first)
        #expect(followed.method == .get)
        #expect(followed.body.isEmpty)
        #expect(followed.value(forHTTPHeaderField: "Content-Type") == nil)
        #expect(followed.value(forHTTPHeaderField: "Content-Length") == nil)
    }

    /// Nothing really sleeps: without a clock of the test's, a delayed answer comes at once, however long its delay.
    @Test func aDelayedResponseFromAServerWithoutAClockComesAtOnce() async throws {
        let server = StubServer(responses: [StubResponse.text("late").delayed(by: .seconds(3_600))])

        let (data, _) = try await server.makeSession().data(from: server.baseURL)

        #expect(String(bytes: data, encoding: .utf8) == "late")
    }

    @Test func aDelayedResponseComesOnlyWhenTheClockReachesIt() async throws {
        let clock = ManualClock()
        let server = StubServer(responses: [StubResponse.text("late").delayed(by: .seconds(3))], clock: clock)
        let session = server.makeSession()
        let url = server.baseURL
        let response = Task { try await session.data(from: url) }

        await server.waitForRequests(count: 1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(clock.sleeperCount == 1)

        clock.advance(by: .seconds(1))
        let (data, _) = try await response.value
        #expect(String(bytes: data, encoding: .utf8) == "late")
    }

    @Test func cancellingARequestEndsItsDelayedResponse() async {
        let clock = ManualClock()
        let (cancelledSleeps, cancelledSleep) = AsyncStream<Void>.makeStream()
        let reporting = CancellationReportingClock(base: clock, cancelledSleep: cancelledSleep)
        let server = StubServer(responses: [StubResponse.status(200).delayed(by: .seconds(30))], clock: reporting)
        let session = server.makeSession()
        let url = server.baseURL
        let response = Task { try await session.data(from: url) }
        await clock.waitForSleepers(count: 1)

        response.cancel()

        let code = await urlErrorCode { _ = try await response.value }
        #expect(code == .cancelled)
        // The session may report the cancel before it stops the load; the stub's sleep must end once it does.
        for await _ in cancelledSleeps { break }
        #expect(clock.sleeperCount == 0)
        #expect(server.requests.count == 1)
    }

    @Test func waitingForRequestsGivesEveryRequestSoFar() async throws {
        let server = StubServer(responses: [.status(200), .status(200)])
        let session = server.makeSession()
        let url = server.baseURL
        let sends = Task {
            _ = try await session.data(from: url.appending(path: "a"))
            _ = try await session.data(from: url.appending(path: "b"))
        }

        let requests = await server.waitForRequests(count: 2)
        try await sends.value

        #expect(requests.map { $0.url.path() } == ["/a", "/b"])
        #expect(await server.waitForRequests(count: 1).count == 2)
    }

    @Test func waitingForRequestsEndsWhenTheWaitingTaskIsCancelled() async {
        let server = StubServer()
        let wait = Task { await server.waitForRequests(count: 1) }
        wait.cancel()
        #expect(await wait.value.isEmpty)
    }
}

@Suite(.timeLimit(.minutes(1))) struct StubServerWithAPIClientTests {
    @Test func aClientDecodesTheServersAnswer() async throws {
        let server = StubServer(responses: [try .json(Profile(id: "42", name: "Ada"))])
        let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil)

        let profile = try await client.send(.profile(id: "42"))

        #expect(profile == Profile(id: "42", name: "Ada"))
        #expect(server.requests.map { $0.url.path() } == ["/profiles/42"])
    }

    @Test func aClientRetryWaitsAsLongAsTheServerAsks() async throws {
        let clock = ImmediateClock()
        let server = StubServer(responses: [
            .status(503, headers: ["Retry-After": "2"]),
            try .json(Profile(id: "42", name: "Ada"))
        ])
        let client = APIClient(
            baseURL: server.baseURL,
            route: server.makeRoute(),
            retryPolicy: RetryPolicy(
                backoff: Backoff(initialDelay: .milliseconds(500), maximumDelay: .seconds(30), jitter: 0)
            ),
            timeout: nil,
            clock: clock
        )

        _ = try await client.send(.profile(id: "42"))

        #expect(clock.sleeps == [.seconds(2)])
        #expect(server.requests.count == 2)
    }

    @Test func aRedirectTheClientRefusesEndsWithTheRedirectsOwnAnswer() async {
        let other = StubServer(responses: [.status(200)])
        let insecure = URL(string: "http://\(other.host)/") ?? other.baseURL
        let server = StubServer(responses: [.redirect(to: insecure)])
        let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), retryPolicy: .never, timeout: nil)

        do {
            let profile = try await client.send(.profile(id: "42"))
            Issue.record("Expected the redirect's own answer, got \(profile)")
        } catch let error as APIError {
            guard case .unacceptableStatus(let response, _) = error else {
                Issue.record("Expected the redirect's own answer, got \(error)")
                return
            }
            #expect(response.statusCode == 302)
        } catch {
            Issue.record("Expected an APIError, got \(error)")
        }
        #expect(server.requests.count == 1)
        #expect(other.requests.isEmpty)
    }

    @Test func aServerThatNeverAnswersTimesTheClientOutOnTheManualClock() async {
        let clock = ManualClock()
        let server = StubServer(responses: [.noAnswer])
        let client = APIClient(
            baseURL: server.baseURL,
            route: server.makeRoute(),
            retryPolicy: .never,
            timeout: .seconds(10),
            clock: clock
        )
        let response = Task { try await client.send(.profile(id: "42")) }

        await server.waitForRequests(count: 1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))

        do {
            let profile = try await response.value
            Issue.record("Expected the request to time out, got \(profile)")
        } catch let error as APIError {
            guard case .timedOut = error else {
                Issue.record("Expected the request to time out, got \(error)")
                return
            }
        } catch {
            Issue.record("Expected an APIError, got \(error)")
        }
    }
}
