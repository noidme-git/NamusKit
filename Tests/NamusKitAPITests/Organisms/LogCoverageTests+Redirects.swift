import Foundation
import Testing
@testable import NamusKitAPI

/// What the client logs of a redirect it refuses because its endpoint follows none.
extension LogCoverageTests {
    @Test func aRedirectAnEndpointFollowsNoneOfIsLogged() async throws {
        let elsewhere = StubServer()
        let server = StubServer([.redirect(location: elsewhere.baseURL.appending(path: "alice"))])
        var endpoint = personal()
        endpoint.followsRedirects = false
        _ = try? await makeClient(server, log: log).send(endpoint)

        expectEntry(.warning, "api.redirects", "Didn't follow a 302 redirect: the endpoint follows none")
        #expect(elsewhere.requests.isEmpty)
        expectNothingPersonal(server, elsewhere)
    }
}
