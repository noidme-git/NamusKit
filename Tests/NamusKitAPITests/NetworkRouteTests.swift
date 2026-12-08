import Foundation
import Testing
@testable import NamusKitAPI

struct NetworkRouteTests {
    let request = URLRequest(url: URL(string: "https://api.example.com/v1/items") ?? URL(filePath: "/"))

    // MARK: The direct route

    @Test func theDirectRouteKeepsNothingBetweenRequests() {
        let configuration = DirectRoute().session(for: request).configuration
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.httpShouldSetCookies == false)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.urlCache == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
    }

    @Test func theDirectRouteDoesntWaitForANetwork() {
        #expect(DirectRoute().session(for: request).configuration.waitsForConnectivity == false)
    }

    @Test func adjustmentsGoOnTopOfThePrivateDefaults() {
        let route = DirectRoute { configuration in
            configuration.httpAdditionalHeaders = ["User-Agent": "Example/1.0"]
        }
        let configuration = route.session(for: request).configuration
        #expect(configuration.httpAdditionalHeaders?["User-Agent"] as? String == "Example/1.0")
        #expect(configuration.urlCache == nil)
    }

    @Test func theDirectRouteKeepsOneSessionForEveryRequest() {
        let route = DirectRoute()
        #expect(route.session(for: request) === route.session(for: request))
    }

    // MARK: The switch

    @Test func theSwitchIsReadForEveryRequest() async throws {
        let direct = URLSession(configuration: .ephemeral)
        let hidden = URLSession(configuration: .ephemeral)
        let isPrivate = Flag(true)
        let route = SwitchableRoute(direct: FakeRoute(direct), private: FakePrivateRoute(hidden)) {
            isPrivate.value
        }
        #expect(try await route.session(for: request) === hidden)
        isPrivate.set(false)
        #expect(try await route.session(for: request) === direct)
    }

    @Test func whileTheSwitchIsOnNothingGoesDirect() async {
        let direct = FakeRoute(URLSession(configuration: .ephemeral))
        let route = SwitchableRoute(direct: direct, private: FakePrivateRoute(nil)) { true }
        let error = await #expect(throws: APIError.self) {
            try await route.session(for: request)
        }
        #expect(error?.kind == .routeUnavailable)
        #expect(direct.asked.value == 0)
    }
}

struct RedirectGuardTests {
    /// Follows a redirect from `source` to `target` with a request carrying credentials and one other header.
    func redirect(from source: String, to target: String) throws -> URLRequest? {
        var request = URLRequest(url: try #require(URL(string: target)))
        request.setValue("Bearer secret", forHTTPHeaderField: "Authorization")
        request.setValue("Basic proxy", forHTTPHeaderField: "Proxy-Authorization")
        request.setValue("session=1", forHTTPHeaderField: "Cookie")
        request.setValue("1", forHTTPHeaderField: "X-Trace")
        return RedirectGuard.redirect(request, from: URL(string: source))
    }

    @Test func aRedirectWithinTheOriginKeepsItsCredentials() throws {
        let target = "https://API.example.com:443/v1/b"
        let followed = try #require(try redirect(from: "https://api.example.com/v1/a", to: target))
        #expect(followed.value(forHTTPHeaderField: "Authorization") == "Bearer secret")
        #expect(followed.value(forHTTPHeaderField: "Cookie") == "session=1")
    }

    @Test(arguments: ["https://cdn.example.com/file", "https://api.example.com:8443/v1/b", "https://other.example/x"])
    func aRedirectToAnotherOriginDropsItsCredentials(target: String) throws {
        let followed = try #require(try redirect(from: "https://api.example.com/v1/a", to: target))
        #expect(followed.url?.absoluteString == target)
        #expect(followed.value(forHTTPHeaderField: "Authorization") == nil)
        #expect(followed.value(forHTTPHeaderField: "Proxy-Authorization") == nil)
        #expect(followed.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(followed.value(forHTTPHeaderField: "X-Trace") == "1")
    }

    @Test func aRedirectFromHTTPSToHTTPIsntFollowed() throws {
        #expect(try redirect(from: "https://api.example.com/a", to: "http://api.example.com/a") == nil)
    }

    @Test func anUpgradeToHTTPSIsFollowedWithoutCredentials() throws {
        let followed = try #require(try redirect(from: "http://api.example.com/a", to: "https://api.example.com/a"))
        #expect(followed.value(forHTTPHeaderField: "Authorization") == nil)
    }
}
