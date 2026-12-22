import Foundation
import NamusKitAPI
@testable import NamusKitRealtime
import Synchronization
import Testing

struct URLSessionWebSocketConnectorTests {
    /// A route that can't carry anything: a private route still starting.
    private struct UnavailableRoute: PrivateRoute {
        func session(for request: URLRequest) async throws(APIError) -> URLSession {
            throw .routeUnavailable
        }
    }

    /// A private switch the test turns on.
    private final class Switch: Sendable {
        private let value = Mutex(false)
        var isOn: Bool { value.withLock { $0 } }
        func turnOn() { value.withLock { $0 = true } }
    }

    @Test(arguments: [
        "https://example.com/socket",
        "http://example.com/socket",
        "ftp://example.com/socket",
        "wss:///socket",
        "/socket"
    ])
    func aURLThatIsntWebSocketIsRefusedBeforeAnythingIsSent(url: String) async throws {
        let connector = URLSessionWebSocketConnector(route: UnavailableRoute())
        let request = URLRequest(url: try #require(URL(string: url)))
        await #expect(throws: RealtimeError.invalidURL) {
            _ = try await connector.connect(request)
        }
    }

    @Test func aRouteThatCantCarrySocketsNowFailsTheAttempt() async {
        let connector = URLSessionWebSocketConnector(route: UnavailableRoute())
        await #expect(throws: RealtimeError.routeUnavailable) {
            _ = try await connector.connect(socketRequest)
        }
    }

    @Test func theSchemeMayBeInAnyCase() async {
        let connector = URLSessionWebSocketConnector(route: UnavailableRoute())
        let request = URLRequest(url: URL(string: "WSS://example.com/socket")!)
        await #expect(throws: RealtimeError.routeUnavailable) {
            _ = try await connector.connect(request)
        }
    }

    @Test func theRoutesChangesReachTheConnection() async throws {
        let setting = Switch()
        let route = SwitchableRoute(direct: DirectRoute(), private: UnavailableRoute()) { setting.isOn }
        let connector = URLSessionWebSocketConnector(route: route)
        var changes = connector.networkRouteChanges().makeAsyncIterator()
        _ = try await route.session(for: socketRequest)

        setting.turnOn()
        await route.apply()
        #expect(await changes.next() != nil)
    }

    // MARK: Errors

    @Test func transferErrorsSayWhatWentWrong() {
        #expect(RealtimeError(transferError: CancellationError()) == .cancelled)
        #expect(RealtimeError(transferError: URLError(.cancelled)) == .cancelled)
        #expect(RealtimeError(transferError: URLError(.timedOut)) == .timedOut)
        let offline = URLError(.notConnectedToInternet)
        #expect(RealtimeError(transferError: offline) == .connectionFailed(.notConnectedToInternet))
        let tooLarge = NSError(domain: NSPOSIXErrorDomain, code: Int(EMSGSIZE))
        #expect(RealtimeError(transferError: tooLarge) == .messageTooLarge)
        let reset = NSError(domain: NSPOSIXErrorDomain, code: Int(ECONNRESET))
        #expect(RealtimeError(transferError: reset) == .connectionFailed(.networkConnectionLost))
        let other = NSError(domain: "SomethingElse", code: 1)
        #expect(RealtimeError(transferError: other) == .connectionFailed(.unknown))
    }

    // MARK: Retry-After

    private func response(_ headers: [String: String]) throws -> HTTPURLResponse {
        let url = try #require(socketRequest.url)
        return try #require(HTTPURLResponse(url: url, statusCode: 503, httpVersion: "HTTP/1.1", headerFields: headers))
    }

    @Test func aRetryAfterInSecondsIsRead() throws {
        #expect(RetryAfter.delay(in: try response(["Retry-After": "120"]), now: .now) == .seconds(120))
        #expect(RetryAfter.delay(in: try response(["Retry-After": " 7 "]), now: .now) == .seconds(7))
    }

    @Test func aRetryAfterDateIsMeasuredOnTheServersClock() throws {
        let headers = ["Retry-After": "Wed, 21 Oct 2026 07:28:30 GMT", "Date": "Wed, 21 Oct 2026 07:28:00 GMT"]
        #expect(RetryAfter.delay(in: try response(headers), now: .distantPast) == .seconds(30))
    }

    @Test func aRetryAfterDateWithoutADateHeaderIsMeasuredOnTheDevicesClock() throws {
        let now = try Date.HTTPFormatStyle().parse("Wed, 21 Oct 2026 07:28:00 GMT")
        let headers = ["Retry-After": "Wed, 21 Oct 2026 07:29:00 GMT"]
        #expect(RetryAfter.delay(in: try response(headers), now: now) == .seconds(60))
    }

    @Test func aRetryAfterInThePastMeansNoWait() throws {
        let headers = ["Retry-After": "Wed, 21 Oct 2026 07:28:00 GMT", "Date": "Wed, 21 Oct 2026 07:30:00 GMT"]
        #expect(RetryAfter.delay(in: try response(headers), now: .now) == .zero)
    }

    @Test(arguments: ["", "soon", "-5", "1.5"])
    func aRetryAfterThatCantBeReadIsIgnored(value: String) throws {
        #expect(RetryAfter.delay(in: try response(["Retry-After": value]), now: .now) == nil)
    }

    @Test func noRetryAfterMeansNoWaitWasAskedFor() throws {
        #expect(RetryAfter.delay(in: try response([:]), now: .now) == nil)
    }
}
