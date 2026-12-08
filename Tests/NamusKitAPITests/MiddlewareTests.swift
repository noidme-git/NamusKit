import Foundation
import Testing
@testable import NamusKitAPI

@Suite(.timeLimit(.minutes(1)))
struct AuthorizationMiddlewareTests {
    let request = URLRequest(url: URL(string: "https://api.example.com/v1/items") ?? URL(filePath: "/"))

    @Test func aBearerTokenIsSent() async throws {
        let middleware = AuthorizationMiddleware.bearer { "abc123" }
        let sent = Recorder<String?>()
        _ = try await middleware.intercept(request) { request in
            sent.append(request.value(forHTTPHeaderField: "Authorization"))
            return (Data(), makeResponse(200))
        }
        #expect(sent.all == ["Bearer abc123"])
    }

    @Test func withoutACredentialTheRequestGoesAsItIs() async throws {
        let middleware = AuthorizationMiddleware(credential: { nil })
        var preset = request
        preset.setValue("Custom xyz", forHTTPHeaderField: "Authorization")
        let sent = Recorder<String?>()
        _ = try await middleware.intercept(preset) { request in
            sent.append(request.value(forHTTPHeaderField: "Authorization"))
            return (Data(), makeResponse(200))
        }
        #expect(sent.all == ["Custom xyz"])
    }

    @Test func aCredentialThatFailsStopsTheRequest() async {
        let middleware = AuthorizationMiddleware.bearer { throw TestFailure() }
        let sent = Counter()
        let error = await #expect(throws: APIError.self) {
            try await middleware.intercept(request) { _ in
                sent.increment()
                return (Data(), makeResponse(200))
            }
        }
        #expect(error?.kind == .credentialUnavailable)
        #expect(sent.value == 0)
    }

    @Test func aCancelledCredentialIsACancellation() async {
        let middleware = AuthorizationMiddleware.bearer { throw CancellationError() }
        let error = await #expect(throws: APIError.self) {
            try await middleware.intercept(request) { _ in (Data(), makeResponse(200)) }
        }
        #expect(error?.kind == .cancelled)
    }

    @Test func a401IsSentOnceMoreWithARenewedCredential() async throws {
        let renewals = Counter()
        let middleware = AuthorizationMiddleware.bearer {
            "old"
        } renew: {
            renewals.increment()
            return "new"
        }
        let sent = Recorder<String?>()
        let (_, response) = try await middleware.intercept(request) { request in
            let credential = request.value(forHTTPHeaderField: "Authorization")
            sent.append(credential)
            return (Data(), makeResponse(credential == "Bearer new" ? 200 : 401))
        }
        #expect(response.statusCode == 200)
        #expect(sent.all == ["Bearer old", "Bearer new"])
        #expect(renewals.value == 1)
    }

    @Test func aSecond401IsTheAnswer() async throws {
        let middleware = AuthorizationMiddleware.bearer { "old" } renew: { "new" }
        let sent = Counter()
        let (_, response) = try await middleware.intercept(request) { _ in
            sent.increment()
            return (Data(), makeResponse(401))
        }
        #expect(response.statusCode == 401)
        #expect(sent.value == 2)
    }

    @Test func withoutRenewalA401IsTheAnswer() async throws {
        let middleware = AuthorizationMiddleware.bearer { "old" }
        let sent = Counter()
        let (_, response) = try await middleware.intercept(request) { _ in
            sent.increment()
            return (Data(), makeResponse(401))
        }
        #expect(response.statusCode == 401)
        #expect(sent.value == 1)
    }

    @Test func aRenewalWithNothingNewKeepsThe401() async throws {
        let middleware = AuthorizationMiddleware.bearer { "old" } renew: { nil }
        let sent = Counter()
        let (_, response) = try await middleware.intercept(request) { _ in
            sent.increment()
            return (Data(), makeResponse(401))
        }
        #expect(response.statusCode == 401)
        #expect(sent.value == 1)
    }

    @Test func aRenewalThatFailsFailsTheRequest() async {
        let middleware = AuthorizationMiddleware.bearer { "old" } renew: { throw TestFailure() }
        let sent = Counter()
        let error = await #expect(throws: APIError.self) {
            try await middleware.intercept(request) { _ in
                sent.increment()
                return (Data(), makeResponse(401))
            }
        }
        #expect(error?.kind == .credentialUnavailable)
        #expect(sent.value == 1)
    }

    /// The answer of a server that accepts only the token `valid`, after recording the credential it saw.
    static func answer(
        _ request: URLRequest,
        accepting valid: String,
        seen: Recorder<String?>
    ) -> (Data, HTTPURLResponse) {
        let credential = request.value(forHTTPHeaderField: "Authorization")
        seen.append(credential)
        return (Data(), makeResponse(credential == "Bearer \(valid)" ? 200 : 401))
    }

    @Test func requestsRefusedTogetherShareOneRenewal() async throws {
        let tokens = TokenStore("old")
        let gate = Gate()
        let middleware = tokens.middleware(holdingRenewalsAt: gate)
        let copy = middleware
        let renewal = try #require(middleware.renewal)
        let request = self.request
        let seen = Recorder<String?>()
        let sending = Task {
            try await withThrowingTaskGroup(of: Int.self) { group in
                for number in 0..<6 {
                    let sender = number.isMultiple(of: 2) ? middleware : copy
                    group.addTask {
                        let (_, response) = try await sender.intercept(request) { request in
                            Self.answer(request, accepting: "token-1", seen: seen)
                        }
                        return response.statusCode
                    }
                }
                return try await group.reduce(into: [Int]()) { $0.append($1) }
            }
        }
        // The renewal is held until all six refused requests wait for it, so they overlap whatever the scheduling.
        await renewal.waitForWaiters(6)
        gate.open()
        let statuses = try await sending.value
        #expect(tokens.renewals.all == ["token-1"])
        #expect(statuses == Array(repeating: 200, count: 6))
        #expect(seen.all.filter { $0 == "Bearer token-1" }.count == 6)
    }

    @Test func aRequestCancelledWhileWaitingForARenewalStopsAtOnceAndTheRenewalGoesOn() async throws {
        let tokens = TokenStore("old")
        let gate = Gate()
        let middleware = tokens.middleware(holdingRenewalsAt: gate)
        let renewal = try #require(middleware.renewal)
        let request = self.request
        let seen = Recorder<String?>()
        let waiting = Task {
            try await middleware.intercept(request) { Self.answer($0, accepting: "token-1", seen: seen) }
        }
        await renewal.waitForWaiters(1)
        waiting.cancel()
        // The renewal is still held, so the request can only have ended by leaving its wait.
        let error = await #expect(throws: APIError.self) {
            try await waiting.value
        }
        #expect(error?.kind == .cancelled)
        // The renewal wasn't cancelled with the request: once let go, it ends, and the next request goes with the
        // token it gave, without being refused or renewing again.
        gate.open()
        await tokens.renewals.waitForCount(1)
        let (_, response) = try await middleware.intercept(request) { request in
            Self.answer(request, accepting: "token-1", seen: seen)
        }
        #expect(response.statusCode == 200)
        #expect(seen.all == ["Bearer old", "Bearer token-1"])
        #expect(tokens.renewals.all == ["token-1"])
    }

    @Test func aRequestCancelledBeforeItWaitsForARenewalStopsAtOnce() async throws {
        let tokens = TokenStore("old")
        let gate = Gate()
        let middleware = tokens.middleware(holdingRenewalsAt: gate)
        let renewal = try #require(middleware.renewal)
        let request = self.request
        let seen = Recorder<String?>()
        let first = Task {
            try await middleware.intercept(request) { Self.answer($0, accepting: "token-1", seen: seen) }
        }
        await renewal.waitForWaiters(1)
        // A request whose task is already cancelled when it's refused doesn't join the renewal.
        let second = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return try await middleware.intercept(request) { Self.answer($0, accepting: "token-1", seen: seen) }
        }
        let error = await #expect(throws: APIError.self) {
            try await second.value
        }
        #expect(error?.kind == .cancelled)
        gate.open()
        let (_, response) = try await first.value
        #expect(response.statusCode == 200)
        #expect(tokens.renewals.all == ["token-1"])
    }

    @Test func aRequestSentWithAnOlderCredentialIsSentWithTheCurrentOneWithoutRenewing() async throws {
        let tokens = TokenStore("old")
        let seen = Recorder<String?>()
        let (_, response) = try await tokens.middleware().intercept(request) { request in
            // Another part of the app puts a newer token in use while this request is on its way.
            tokens.replace(with: "newer")
            return Self.answer(request, accepting: "newer", seen: seen)
        }
        #expect(response.statusCode == 200)
        #expect(seen.all == ["Bearer old", "Bearer newer"])
        #expect(tokens.renewals.all.isEmpty)
    }

    @Test func aRenewedCredentialRefusedLaterIsRenewedAgain() async throws {
        let tokens = TokenStore("old")
        let middleware = tokens.middleware()
        let seen = Recorder<String?>()
        _ = try await middleware.intercept(request) { Self.answer($0, accepting: "token-1", seen: seen) }
        _ = try await middleware.intercept(request) { Self.answer($0, accepting: "token-2", seen: seen) }
        #expect(tokens.renewals.all == ["token-1", "token-2"])
        #expect(seen.all == ["Bearer old", "Bearer token-1", "Bearer token-1", "Bearer token-2"])
    }
}

struct SigningMiddlewareTests {
    let request = URLRequest(url: URL(string: "https://api.example.com/v1/items?page=2") ?? URL(filePath: "/"))

    @Test func theSignerSeesTheRequestAsItGoesOut() async throws {
        let signed = Recorder<URLRequest>()
        let middleware = SigningMiddleware { request in
            signed.append(request)
            return ["X-Signature": "sig-\(request.httpBody?.count ?? 0)"]
        }
        var outgoing = request
        outgoing.httpMethod = "POST"
        outgoing.httpBody = Data("hello".utf8)
        let sent = Recorder<String?>()
        _ = try await middleware.intercept(outgoing) { request in
            sent.append(request.value(forHTTPHeaderField: "X-Signature"))
            return (Data(), makeResponse(200))
        }
        let seen = try #require(signed.all.first)
        #expect(seen.httpMethod == "POST")
        #expect(seen.url?.query() == "page=2")
        #expect(sent.all == ["sig-5"])
    }

    @Test func aSignerThatFailsStopsTheRequest() async {
        let middleware = SigningMiddleware { _ in throw TestFailure() }
        let sent = Counter()
        let error = await #expect(throws: APIError.self) {
            try await middleware.intercept(request) { _ in
                sent.increment()
                return (Data(), makeResponse(200))
            }
        }
        #expect(error?.kind == .signingFailed)
        #expect(sent.value == 0)
    }
}
