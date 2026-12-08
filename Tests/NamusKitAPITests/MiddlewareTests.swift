import Foundation
import Testing
@testable import NamusKitAPI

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
        #expect(error?.kind == .authenticationFailed)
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
        #expect(error?.kind == .authenticationFailed)
        #expect(sent.value == 0)
    }
}
