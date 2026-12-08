import Foundation

/// The path requests take between this device and the server: the `URLSession` that carries them.
///
/// The client asks its route for a session for every attempt, just before the attempt is sent, so a change in the
/// route (a private network becoming ready, or the user turning it on) applies to the very next attempt.
public protocol NetworkRoute: Sendable {
    /// The session to send `request` on.
    ///
    /// - Parameter request: The request about to be sent, for a route that picks a session by its destination.
    /// - Throws: ``APIError/routeUnavailable`` when the route can't carry requests now, or ``APIError/cancelled``
    ///   when the waiting task is cancelled.
    func session(for request: URLRequest) async throws(APIError) -> URLSession
}

/// A route that hides the device's network address from the servers it reaches, as a route through Tor does.
///
/// A private route never lets a request go any other way: until it can carry requests privately, it throws
/// ``APIError/routeUnavailable`` rather than return a session that would reveal the device's address. It may wait a
/// while for its network to become ready before it gives up.
public protocol PrivateRoute: NetworkRoute {}

/// The direct route: requests go straight from the device, on an ephemeral session that keeps nothing between them.
///
/// The session stores no cookies, cache or credentials, so a server, or a proxy in front of it, can't tie one request
/// to another by something the session kept. It doesn't wait for a network to appear: with none, a request fails at
/// once, and the retry policy decides what happens next.
public final class DirectRoute: NetworkRoute {
    private let session: URLSession

    /// Creates a direct route with its own session.
    ///
    /// - Parameter configure: Adjusts the session's configuration after the route has made it private: for example,
    ///   to add `httpAdditionalHeaders` or, in tests, `protocolClasses`.
    public init(configure: (URLSessionConfiguration) -> Void = { _ in }) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.urlCredentialStorage = nil
        configuration.waitsForConnectivity = false
        configure(configuration)
        session = URLSession(configuration: configuration)
    }

    deinit {
        session.finishTasksAndInvalidate()
    }

    /// The route's session: the same one for every request, so connections are reused.
    ///
    /// - Parameter request: The request about to be sent.
    public func session(for request: URLRequest) -> URLSession {
        session
    }
}

/// A route that follows a switch, such as a "hide my address" setting: the private route while the switch is on,
/// the direct route while it's off.
///
/// The switch is read for every attempt. While it's on, requests go only through the private route: when that route
/// isn't ready, they fail with ``APIError/routeUnavailable`` and never fall back to the direct one.
public struct SwitchableRoute: NetworkRoute {
    private let directRoute: any NetworkRoute
    private let privateRoute: any PrivateRoute
    private let isPrivate: @Sendable () async -> Bool

    /// Creates a route that follows a switch.
    ///
    /// - Parameters:
    ///   - direct: The route while the switch is off.
    ///   - private: The route while the switch is on.
    ///   - isPrivate: Reads the switch.
    public init(
        direct: some NetworkRoute,
        private: some PrivateRoute,
        isPrivate: @escaping @Sendable () async -> Bool
    ) {
        directRoute = direct
        privateRoute = `private`
        self.isPrivate = isPrivate
    }

    /// The private route's session while the switch is on, the direct route's while it's off.
    ///
    /// - Parameter request: The request about to be sent.
    public func session(for request: URLRequest) async throws(APIError) -> URLSession {
        if await isPrivate() {
            return try await privateRoute.session(for: request)
        }
        return try await directRoute.session(for: request)
    }
}

/// Keeps credentials with the server they were meant for when an answer redirects a request.
///
/// Redirects within one origin are followed as they are. A redirect to another origin is followed without the
/// `Authorization`, `Proxy-Authorization` and `Cookie` headers, as browsers do, and one from `https` to anything else
/// isn't followed at all: its answer becomes the request's answer.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        Self.redirect(request, from: response.url)
    }

    /// The request to follow a redirect from `source` with, or `nil` to not follow it.
    static func redirect(_ request: URLRequest, from source: URL?) -> URLRequest? {
        guard let source, let target = request.url else { return nil }
        if source.scheme?.lowercased() == "https", target.scheme?.lowercased() != "https" {
            return nil
        }
        if Origin(source) == Origin(target) {
            return request
        }
        var request = request
        for field in ["Authorization", "Proxy-Authorization", "Cookie"] {
            request.setValue(nil, forHTTPHeaderField: field)
        }
        return request
    }

    /// Where a URL's requests go: its scheme, host and port, with the port filled in for `http` and `https`.
    private struct Origin: Equatable {
        private static let defaultPorts = ["https": 443, "http": 80]

        let scheme: String?
        let host: String?
        let port: Int?

        init(_ url: URL) {
            scheme = url.scheme?.lowercased()
            host = url.host(percentEncoded: false)?.lowercased()
            port = url.port ?? scheme.flatMap { Self.defaultPorts[$0] }
        }
    }
}
