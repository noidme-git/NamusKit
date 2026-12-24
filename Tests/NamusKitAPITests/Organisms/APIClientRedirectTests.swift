import Foundation
import Testing
@testable import NamusKitAPI

/// Redirects through a real session, which asks the client's redirect guard how to follow them, on both ways the
/// client reads an answer: whole, and, for an endpoint with a limit on its answer, as it comes.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientRedirectTests {
    /// An endpoint carrying a key of its own, and a field that describes the content it asks for, read with no limit
    /// on its answer or with `limit`.
    func endpoint(readingAtMost limit: Int?) -> Endpoint<Void> {
        var endpoint = Endpoint<Void>(path: "start", headers: ["X-Api-Key": "key-456", "Accept": "application/json"])
        endpoint.maximumResponseBytes = limit
        return endpoint
    }

    /// A client of `server` that sends a bearer token and signs every request.
    func credentialedClient(_ server: StubServer) -> APIClient {
        makeClient(server, middleware: [
            AuthorizationMiddleware.bearer { "secret-token" },
            SigningMiddleware { _ in ["X-Signature": "sig-123"] }
        ])
    }

    @Test(arguments: [nil, 1_000_000] as [Int?])
    func aRedirectToAnotherOriginTakesNoCredentialKeyOrSignatureThere(readingAtMost limit: Int?) async throws {
        let elsewhere = StubServer()
        let server = StubServer([.redirect(location: elsewhere.baseURL.appending(path: "landing"))])
        try await credentialedClient(server).send(endpoint(readingAtMost: limit))
        let first = try #require(server.requests.first)
        #expect(first.header("Authorization") == "Bearer secret-token")
        #expect(first.header("X-Api-Key") == "key-456")
        let landed = try #require(elsewhere.requests.first)
        #expect(landed.url.lastPathComponent == "landing")
        for field in ["Authorization", "X-Api-Key", "X-Signature"] {
            #expect(landed.header(field) == nil, "\(field) went to another origin")
        }
        #expect(landed.header("Accept") == "application/json")
    }

    @Test(arguments: [nil, 1_000_000] as [Int?])
    func anEndpointThatFollowsNoRedirectsGetsTheRedirectsOwnAnswer(readingAtMost limit: Int?) async throws {
        let elsewhere = StubServer()
        let server = StubServer([.redirect(location: elsewhere.baseURL.appending(path: "landing"))])
        server.queue(.redirect(location: server.baseURL.appending(path: "landing")))
        var endpoint = endpoint(readingAtMost: limit)
        endpoint.followsRedirects = false
        let client = makeClient(server)

        for _ in 0..<2 {
            let error = await #expect(throws: APIError.self) { try await client.send(endpoint) }
            #expect(error?.statusCode == 302)
        }
        #expect(server.requests.map(\.url.lastPathComponent) == ["start", "start"])
        #expect(elsewhere.requests.isEmpty)
    }

    @Test(arguments: [nil, 1_000_000] as [Int?])
    func aRedirectWithinTheOriginKeepsEveryField(readingAtMost limit: Int?) async throws {
        let server = StubServer()
        server.queue(.redirect(location: server.baseURL.appending(path: "landing")))
        try await credentialedClient(server).send(endpoint(readingAtMost: limit))
        #expect(server.requests.map(\.url.lastPathComponent) == ["start", "landing"])
        let landed = try #require(server.requests.last)
        #expect(landed.header("Authorization") == "Bearer secret-token")
        #expect(landed.header("X-Api-Key") == "key-456")
        #expect(landed.header("X-Signature") == "sig-123")
    }
}
