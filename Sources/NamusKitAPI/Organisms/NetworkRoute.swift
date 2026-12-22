import Foundation
import NamusKitCore
import Synchronization

/// The path requests take between this device and the server: the `URLSession` that carries them.
///
/// The client asks its route for a session for every attempt, just before the attempt is sent, so a change in the
/// route (a private network becoming ready, or the user turning it on) applies to the very next attempt. A socket
/// asks once, as it opens, so a route that can change signals each change on ``changes()``, and the sockets that
/// follow it open again on the route as it is then.
public protocol NetworkRoute: Sendable {
    /// The session to send `request` on.
    ///
    /// - Parameter request: The request about to be sent, for a route that picks a session by its destination.
    /// - Throws: ``APIError/routeUnavailable`` when the route can't carry requests now, or ``APIError/cancelled``
    ///   when the waiting task is cancelled.
    func session(for request: URLRequest) async throws(APIError) -> URLSession

    /// A signal each time traffic already under way must leave the way it took, such as a socket opened directly
    /// once a private switch is on: whoever keeps a connection open on the route closes it, and opens it again on a
    /// session asked for after the signal.
    ///
    /// Each call makes a new stream, which gets the changes from then on, one signal for any number of changes
    /// signalled while its reader was busy, and ends when the route goes. A route that wraps another passes on each
    /// change the other signals while traffic it sent that way may still be under way. A route that always takes the
    /// same way keeps the default, a stream that ends at once.
    func changes() -> AsyncStream<Void>
}

extension NetworkRoute {
    /// No changes: a stream that ends at once, for a route that always takes the same way.
    public func changes() -> AsyncStream<Void> {
        AsyncStream { $0.finish() }
    }
}

/// A route that hides the device's network address from the servers it reaches, as a route through Tor does.
///
/// A private route never lets a request go any other way: until it can carry requests privately, it throws
/// ``APIError/routeUnavailable`` rather than return a session that would reveal the device's address. It may wait a
/// while for its network to become ready before it gives up.
public protocol PrivateRoute: NetworkRoute {}

/// The direct route: requests go straight from the device, on an ephemeral session.
///
/// The session keeps no cookies, cache or credentials between requests. It doesn't wait for a network to appear: with
/// none, a request fails at once, and the retry policy decides what happens next.
public final class DirectRoute: NetworkRoute {
    private let session: URLSession

    /// Creates a direct route with its own session.
    ///
    /// - Parameter configure: Adjusts the session's configuration after the route has set it to keep nothing: for
    ///   example, to add `httpAdditionalHeaders` or, in tests, `protocolClasses`. The session sends those headers
    ///   with every request, redirects to other servers included, so never put a credential in them: give it to a
    ///   middleware such as ``AuthorizationMiddleware``.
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
///
/// A socket reads the switch once, as it opens, so call ``apply()`` after every change of the switch: when a session
/// went out on the route the switch no longer picks, it signals a change on ``changes()``, and the sockets that follow
/// it close and open again on the route the switch picks. `PrivateNetwork`, in NamusKitTor, does both for a Tor route.
///
/// It passes on the changes the direct and the private route signal of their own, each while a session took that route
/// since the last change, so a socket may still be open on it.
public struct SwitchableRoute: NetworkRoute {
    private let directRoute: any NetworkRoute
    private let privateRoute: any PrivateRoute
    private let isPrivate: @Sendable () async -> Bool
    /// The routes sessions took, the streams of changes, and the following of the two routes' own changes, shared by
    /// the route's copies.
    private let choices: SwitchableRouteChoices
    private let log: Log

    /// Creates a route that follows a switch.
    ///
    /// - Parameters:
    ///   - direct: The route while the switch is off.
    ///   - private: The route while the switch is on.
    ///   - isPrivate: Reads the switch.
    ///   - log: Where the route logs, under "api.route", which route requests take once the switch changes, when
    ///     the private route can't carry them, and the changes it signals.
    public init(
        direct: some NetworkRoute,
        private: some PrivateRoute,
        isPrivate: @escaping @Sendable () async -> Bool,
        log: Log = .disabled
    ) {
        directRoute = direct
        privateRoute = `private`
        self.isPrivate = isPrivate
        var log = log
        log.category = "api.route"
        self.log = log
        choices = SwitchableRouteChoices(log: log)
        choices.follow(direct.changes(), ofPrivateRoute: false)
        choices.follow(`private`.changes(), ofPrivateRoute: true)
    }

    /// The private route's session while the switch is on, the direct route's while it's off.
    ///
    /// A switch read before an ``apply()`` that ends while it's read is read again, so no session takes a route the
    /// switch had left by the time the change was signalled.
    ///
    /// - Parameter request: The request about to be sent.
    public func session(for request: URLRequest) async throws(APIError) -> URLSession {
        let (isPrivate, isNewRoute) = await takeRoute()
        if isNewRoute {
            log.notice("Requests take the \(public: isPrivate ? "private" : "direct") route")
        }
        guard isPrivate else {
            return try await directRoute.session(for: request)
        }
        do throws(APIError) {
            return try await privateRoute.session(for: request)
        } catch {
            log.debug("The private route has no session (\(error)); not falling back to the direct route")
            throw error
        }
    }

    /// Reads the switch and, when a session went out on the route it no longer picks, signals a change on
    /// ``changes()``. Call it after every change of the switch.
    ///
    /// - Returns: Whether the switch is on, as read.
    @discardableResult
    public func apply() async -> Bool {
        let isPrivate = await isPrivate()
        if choices.apply(isPrivate) {
            log.notice("The switch changed: sockets leave the \(public: isPrivate ? "direct" : "private") route")
        }
        return isPrivate
    }

    /// Reads the switch for a session, and records the route it takes: whether it's the private one, and whether
    /// the last session took the other.
    private func takeRoute() async -> (isPrivate: Bool, isNewRoute: Bool) {
        while true {
            let appliedCount = choices.appliedCount
            let isPrivate = await isPrivate()
            if let isNewRoute = choices.take(isPrivate, ifAppliedCountIs: appliedCount) {
                return (isPrivate, isNewRoute)
            }
        }
    }

    /// A signal each time ``apply()`` finds a session on the route the switch no longer picks, and each time the
    /// direct or the private route signals a change of its own while a session took it since the last change; the
    /// stream ends when the route's last copy goes.
    public func changes() -> AsyncStream<Void> {
        choices.makeStream()
    }
}

/// The routes a ``SwitchableRoute``'s sessions took since the last change, the streams that hear of the next, and the
/// tasks that follow the direct and the private route's own changes, kept for every copy of the route.
private final class SwitchableRouteChoices: Sendable {
    private struct State {
        /// Whether the last session took the private route; `nil` before the first.
        var last: Bool?
        /// The routes sessions took since the last change was signalled, `true` for the private one: a socket may
        /// still be open on each.
        var taken: Set<Bool> = []
        /// How many times the switch was applied, so a session can tell that its reading may be out of date.
        var appliedCount: UInt64 = 0
        var watchers: [UInt64: AsyncStream<Void>.Continuation] = [:]
        var lastWatcherID: UInt64 = 0
        /// The tasks that pass on the direct and the private route's own changes, until the route goes.
        var following: [Task<Void, Never>] = []
    }

    private let state = Mutex(State())
    private let log: Log

    init(log: Log) {
        self.log = log
    }

    deinit {
        let (following, watchers) = state.withLock { ($0.following, Array($0.watchers.values)) }
        for task in following {
            task.cancel()
        }
        for watcher in watchers {
            watcher.finish()
        }
    }

    var appliedCount: UInt64 {
        state.withLock { $0.appliedCount }
    }

    /// Records a session on the private route or the direct one, and gives back whether the last session took the
    /// other; `nil`, recording nothing, when the switch was applied since `appliedCount`, so it must be read again.
    func take(_ isPrivate: Bool, ifAppliedCountIs appliedCount: UInt64) -> Bool? {
        state.withLock { state in
            guard state.appliedCount == appliedCount else { return nil }
            state.taken.insert(isPrivate)
            defer { state.last = isPrivate }
            return state.last != isPrivate
        }
    }

    /// Takes the switch as read, and signals a change when a session took the route it no longer picks. Gives
    /// back whether it signalled.
    func apply(_ isPrivate: Bool) -> Bool {
        state.withLock { state in
            state.appliedCount += 1
            return Self.signalChange(ifTaken: !isPrivate, in: &state)
        }
    }

    /// Passes on each change `changes` brings, the private route's when `isPrivate` and the direct route's otherwise,
    /// when a session took that route since the last change, until the route goes.
    func follow(_ changes: AsyncStream<Void>, ofPrivateRoute isPrivate: Bool) {
        let name = isPrivate ? "private" : "direct"
        let task = Task { [weak self, log] in
            for await _ in changes {
                guard let self else { return }
                if state.withLock({ Self.signalChange(ifTaken: isPrivate, in: &$0) }) {
                    log.notice("The \(public: name) route changed: sockets leave it")
                } else {
                    log.debug("The \(public: name) route changed with no session on it since the last change")
                }
            }
        }
        state.withLock { $0.following.append(task) }
    }

    /// Signals a change to every stream when a session took `route`, `true` for the private one, since the last
    /// change, and starts the record of the routes taken again. Gives back whether it signalled.
    private static func signalChange(ifTaken route: Bool, in state: inout State) -> Bool {
        guard state.taken.contains(route) else { return false }
        state.taken = []
        for watcher in state.watchers.values {
            watcher.yield()
        }
        return true
    }

    /// A stream of the changes signalled from now on.
    func makeStream() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let id = state.withLock { state in
            state.lastWatcherID += 1
            state.watchers[state.lastWatcherID] = continuation
            return state.lastWatcherID
        }
        continuation.onTermination = { [weak self] _ in
            self?.state.withLock { _ = $0.watchers.removeValue(forKey: id) }
        }
        return stream
    }
}

/// Keeps what a request carries for its server with that server when an answer redirects the request.
///
/// A redirect within one origin is followed as it is. A redirect to another origin is followed with only the header
/// fields in ``crossOriginFields``, which describe the content asked for, so credentials, cookies, signatures, keys
/// and every other field the endpoint or a middleware set stay behind. A redirect to another origin that would carry
/// the request's body there, as a 307 or a 308 does, isn't followed, since a body can hold a credential too, such as a
/// form with a refresh token; nor is a redirect from `https` to anything else. The answer of a redirect not followed
/// becomes the request's answer.
///
/// The session follows a redirect itself, without the middleware, so a credential or a signature can't be made
/// again for the new origin: it's dropped instead.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    /// The header fields a redirect to another origin keeps, in lowercase: they say what content is asked for and in
    /// what form, never who asks for it.
    static let crossOriginFields: Set<String> = [
        "accept", "accept-encoding", "accept-language", "content-encoding", "content-language", "content-type",
        "if-match", "if-modified-since", "if-none-match", "if-range", "if-unmodified-since", "range", "user-agent"
    ]

    /// How a redirect is followed, or why it isn't.
    enum Decision {
        /// Not followed: the redirect leaves `https`.
        case refusedDowngrade
        /// Not followed: the answer or the new request has no URL.
        case refusedWithoutURL
        /// Not followed: the new request would take the request's body to another origin.
        case refusedCarryingBody
        /// Followed as it is, within the origin.
        case followedWithinOrigin(URLRequest)
        /// Followed to another origin, without the fields that don't describe the content asked for.
        case followedToAnotherOrigin(URLRequest, droppedFieldCount: Int)

        /// The request to follow the redirect with, or `nil` when it isn't followed.
        var request: URLRequest? {
            switch self {
            case .refusedDowngrade, .refusedWithoutURL, .refusedCarryingBody: nil
            case .followedWithinOrigin(let request), .followedToAnotherOrigin(let request, _): request
            }
        }
    }

    private let log: Log

    /// Creates a guard that logs what it decides under "api.redirects": never a URL or a header's value.
    init(log: Log = .disabled) {
        var log = log
        log.category = "api.redirects"
        self.log = log
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        let decision = Self.decide(request, from: response.url)
        switch decision {
        case .refusedDowngrade:
            log.warning("Didn't follow a \(response.statusCode) redirect from https to another scheme")
        case .refusedWithoutURL:
            log.warning("Didn't follow a \(response.statusCode) redirect without a URL")
        case .refusedCarryingBody:
            log.warning("Didn't follow a \(response.statusCode) redirect that takes the body to another origin")
        case .followedWithinOrigin:
            log.debug("Followed a \(response.statusCode) redirect within its origin")
        case .followedToAnotherOrigin(_, let dropped):
            log.notice("""
                Followed a \(response.statusCode) redirect to another origin, leaving \(dropped) header fields behind
                """)
        }
        return decision.request
    }

    /// The request to follow a redirect from `source` with, or `nil` to not follow it.
    static func redirect(_ request: URLRequest, from source: URL?) -> URLRequest? {
        decide(request, from: source).request
    }

    /// How to follow a redirect from `source` to `request`, or why not to.
    static func decide(_ request: URLRequest, from source: URL?) -> Decision {
        guard let source, let target = request.url else { return .refusedWithoutURL }
        if source.scheme?.lowercased() == "https", target.scheme?.lowercased() != "https" {
            return .refusedDowngrade
        }
        if Origin(source) == Origin(target) {
            return .followedWithinOrigin(request)
        }
        if request.httpBody?.isEmpty == false || request.httpBodyStream != nil {
            return .refusedCarryingBody
        }
        var redirected = request
        let fields = request.allHTTPHeaderFields ?? [:]
        var dropped = 0
        for field in fields.keys where !crossOriginFields.contains(field.lowercased()) {
            redirected.setValue(nil, forHTTPHeaderField: field)
            dropped += 1
        }
        return .followedToAnotherOrigin(redirected, droppedFieldCount: dropped)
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
