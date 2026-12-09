import Foundation
import Testing
@testable import NamusKitAPI

/// Redirects through a real session, which asks the client's redirect guard how to follow them.
@Suite(.tags(.networking), .timeLimit(.minutes(1)))
struct APIClientRedirectTests {
    /// An endpoint carrying a key of its own, and a field that describes the content it asks for.
    let endpoint = Endpoint<Void>(path: "start", headers: ["X-Api-Key": "key-456", "Accept": "application/json"])

    /// A client of `server` that sends a bearer token and signs every request.
    func credentialedClient(_ server: StubServer) -> APIClient {
        makeClient(server, middleware: [
            AuthorizationMiddleware.bearer { "secret-token" },
            SigningMiddleware { _ in ["X-Signature": "sig-123"] }
        ])
    }

    @Test func aRedirectToAnotherOriginTakesNoCredentialKeyOrSignatureThere() async throws {
        let elsewhere = StubServer()
        let server = StubServer([.redirect(location: elsewhere.baseURL.appending(path: "landing"))])
        try await credentialedClient(server).send(endpoint)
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

    @Test func aRedirectWithinTheOriginKeepsEveryField() async throws {
        let server = StubServer()
        server.queue(.redirect(location: server.baseURL.appending(path: "landing")))
        try await credentialedClient(server).send(endpoint)
        #expect(server.requests.map(\.url.lastPathComponent) == ["start", "landing"])
        let landed = try #require(server.requests.last)
        #expect(landed.header("Authorization") == "Bearer secret-token")
        #expect(landed.header("X-Api-Key") == "key-456")
        #expect(landed.header("X-Signature") == "sig-123")
    }
}
