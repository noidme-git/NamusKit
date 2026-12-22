import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Synchronization
import Testing
@testable import NamusKitAPI

extension Tag {
    /// Tests that send requests through the stub server. No request leaves the process.
    @Tag static var networking: Self
}

/// A sample API resource.
struct Profile: Codable, Equatable, Sendable {
    var id: String
    var name: String
}

extension Endpoint where Response == Profile {
    /// A sample endpoint, made the way an app makes its own.
    static func profile(id: String) -> Endpoint {
        Endpoint(path: "profiles/\(id)")
    }
}

/// The sample profile as a server sends it.
let profileJSON = Data(#"{"id":"42","name":"Zoë"}"#.utf8)

/// A client of `server`. Retries have no jitter, so their waits are exact, and there's no timeout unless a test sets
/// one, since an immediate clock would end it at once. It reads answers whole, with no limit on their bodies, unless a
/// test sets one: `APIClientResponseSizeTests` check the client's own default.
func makeClient(
    _ server: StubServer,
    retryPolicy: RetryPolicy = .withoutJitter,
    timeout: Duration? = nil,
    maximumResponseBytes: Int? = nil,
    middleware: [any Middleware] = [],
    writeBudget: WriteBudget? = nil,
    clock: some Clock<Duration> = ImmediateClock(),
    log: Log = .disabled
) -> APIClient {
    APIClient(
        baseURL: server.baseURL,
        route: server.route(),
        middleware: middleware,
        retryPolicy: retryPolicy,
        timeout: timeout,
        maximumResponseBytes: maximumResponseBytes,
        writeBudget: writeBudget,
        clock: clock,
        log: log
    )
}

/// An error for test closures to throw.
struct TestFailure: Error {}

/// A comparable name for each ``APIError`` case, for assertions.
enum ErrorKind: Equatable, Sendable {
    case invalidURL
    case encodingFailed
    case credentialUnavailable
    case signingFailed
    case routeUnavailable
    case connectionFailed(URLError.Code)
    case timedOut
    case unacceptableStatus(Int)
    case decodingFailed
    case responseTooLarge
    case cancelled
}

extension APIError {
    var kind: ErrorKind {
        switch self {
        case .invalidURL: .invalidURL
        case .encodingFailed: .encodingFailed
        case .credentialUnavailable: .credentialUnavailable
        case .signingFailed: .signingFailed
        case .routeUnavailable: .routeUnavailable
        case .connectionFailed(let error): .connectionFailed(error.code)
        case .timedOut: .timedOut
        case .unacceptableStatus(let response, _): .unacceptableStatus(response.statusCode)
        case .decodingFailed: .decodingFailed
        case .responseTooLarge: .responseTooLarge
        case .cancelled: .cancelled
        }
    }
}

/// An answer with `status` and `headers`.
func makeResponse(_ status: Int, headers: [String: String] = [:]) -> HTTPURLResponse {
    let url = URL(string: "https://api.example.com/v1/") ?? URL(filePath: "/")
    return HTTPURLResponse(url: url, statusCode: status, httpVersion: "HTTP/1.1", headerFields: headers)
        ?? HTTPURLResponse()
}

/// A duration in whole milliseconds, rounded, for comparing computed waits.
func milliseconds(_ duration: Duration) -> Int64 {
    Int64((duration.timeInterval * 1_000).rounded())
}

/// Counts events across tasks.
final class Counter: Sendable {
    private let count = Mutex(0)

    /// Adds one and gives the new count.
    @discardableResult
    func increment() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }

    var value: Int {
        count.withLock { $0 }
    }
}

/// Keeps values in the order they come, across tasks, and tells a test when enough have come.
final class Recorder<Value: Sendable>: Sendable {
    private struct Watcher {
        let count: Int
        let continuation: CheckedContinuation<Void, Never>
    }

    private struct State {
        var values: [Value] = []
        var watchers: [Watcher] = []
    }

    private let state = Mutex(State())

    func append(_ value: Value) {
        let ready = state.withLock { state in
            state.values.append(value)
            let count = state.values.count
            let ready = state.watchers.filter { $0.count <= count }.map(\.continuation)
            state.watchers.removeAll { $0.count <= count }
            return ready
        }
        ready.forEach { $0.resume() }
    }

    var all: [Value] {
        state.withLock { $0.values }
    }

    /// Returns once at least `count` values have come.
    func waitForCount(_ count: Int) async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let arrived = state.withLock { state in
                guard state.values.count < count else { return true }
                state.watchers.append(Watcher(count: count, continuation: continuation))
                return false
            }
            if arrived {
                continuation.resume()
            }
        }
    }
}

/// A token store as an app keeps one: it gives the token in use, and renewing replaces it.
final class TokenStore: Sendable {
    private let token: Mutex<String>
    private let renewalCount = Counter()

    /// The tokens renewals gave, in order: `token-1`, `token-2` and so on.
    let renewals = Recorder<String>()

    init(_ token: String) {
        self.token = Mutex(token)
    }

    /// The token in use.
    var current: String {
        token.withLock { $0 }
    }

    /// Puts `token` in use, as another part of the app might.
    func replace(with token: String) {
        self.token.withLock { $0 = token }
    }

    /// Renews the token: puts `token-<number of renewals>` in use, then records it.
    func renew() -> String {
        let renewed = "token-\(renewalCount.increment())"
        replace(with: renewed)
        renewals.append(renewed)
        return renewed
    }

    /// A middleware that sends this store's token and renews it. With a gate, each renewal first waits for the gate
    /// to open, as a slow token endpoint would.
    func middleware(holdingRenewalsAt gate: Gate? = nil) -> AuthorizationMiddleware {
        AuthorizationMiddleware.bearer { self.current } renew: {
            try await gate?.wait()
            return self.renew()
        }
    }
}

/// Holds the code under test at a point until the test opens it, as a slow server or token endpoint would.
final class Gate: Sendable {
    private struct State {
        var isOpen = false
        var lastID: UInt64 = 0
        var waiting: [UInt64: CheckedContinuation<Void, any Error>] = [:]
    }

    private let state = Mutex(State())

    /// Returns once the gate is open, at once when it already is.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled before the gate opens.
    func wait() async throws {
        let id = state.withLock { state in
            state.lastID += 1
            return state.lastID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                let outcome = state.withLock { state -> Result<Void, any Error>? in
                    if state.isOpen {
                        return .success(())
                    }
                    if Task.isCancelled {
                        return .failure(CancellationError())
                    }
                    state.waiting[id] = continuation
                    return nil
                }
                if let outcome {
                    continuation.resume(with: outcome)
                }
            }
        } onCancel: {
            let waiter = state.withLock { $0.waiting.removeValue(forKey: id) }
            waiter?.resume(throwing: CancellationError())
        }
    }

    /// Opens the gate: every wait, now and later, goes on.
    func open() {
        let waiting = state.withLock { state in
            state.isOpen = true
            let waiting = Array(state.waiting.values)
            state.waiting = [:]
            return waiting
        }
        for waiter in waiting {
            waiter.resume()
        }
    }
}

/// A switch a test can flip while code under test reads it.
final class Flag: Sendable {
    private let state: Mutex<Bool>

    init(_ value: Bool) {
        state = Mutex(value)
    }

    var value: Bool {
        state.withLock { $0 }
    }

    func set(_ value: Bool) {
        state.withLock { $0 = value }
    }
}

/// A route that hands out one session, or fails as a route that isn't ready, and counts how often it's asked.
struct FakeRoute: NetworkRoute {
    let givenSession: URLSession?
    let asked = Counter()

    init(_ session: URLSession?) {
        givenSession = session
    }

    func session(for request: URLRequest) async throws(APIError) -> URLSession {
        asked.increment()
        guard let givenSession else { throw .routeUnavailable }
        return givenSession
    }
}

/// A route that never hands out a session: asking it waits until the waiting task is cancelled.
struct StalledRoute: NetworkRoute {
    func session(for request: URLRequest) async throws(APIError) -> URLSession {
        let (stream, continuation) = AsyncStream<Never>.makeStream()
        for await _ in stream {}
        withExtendedLifetime(continuation) {}
        throw .cancelled
    }
}

/// A private route that hands out one session, or fails as a private route that isn't ready.
struct FakePrivateRoute: PrivateRoute {
    let givenSession: URLSession?

    init(_ session: URLSession?) {
        givenSession = session
    }

    func session(for request: URLRequest) async throws(APIError) -> URLSession {
        guard let givenSession else { throw .routeUnavailable }
        return givenSession
    }
}

/// A route that hands out one session and signals a change each time the test calls ``signalChange()``, as a route
/// does when the traffic on it must move, such as one that changes its exit. It's private, so it can stand on either
/// side of a switchable route.
final class SignallingRoute: PrivateRoute {
    private let givenSession = URLSession(configuration: .ephemeral)
    private let watchers = Mutex<[AsyncStream<Void>.Continuation]>([])

    func session(for request: URLRequest) -> URLSession {
        givenSession
    }

    /// The changes signalled from now on.
    func changes() -> AsyncStream<Void> {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        watchers.withLock { $0.append(continuation) }
        return stream
    }

    /// Signals a change to every stream of changes.
    func signalChange() {
        for watcher in watchers.withLock({ $0 }) {
            watcher.yield()
        }
    }
}

/// A middleware that logs its name when an attempt passes it, and adds the name to an `X-Seen-By` header.
struct TaggingMiddleware: Middleware {
    let name: String
    let log: Recorder<String>

    func intercept(_ request: URLRequest, next: Next) async throws(APIError) -> (Data, HTTPURLResponse) {
        log.append(name)
        var request = request
        let seenBy = request.value(forHTTPHeaderField: "X-Seen-By").map { "\($0),\(name)" } ?? name
        request.setValue(seenBy, forHTTPHeaderField: "X-Seen-By")
        return try await next(request)
    }
}

extension RetryPolicy {
    /// The standard policy without jitter, so its waits are exact: half a second, then a second.
    static let withoutJitter = RetryPolicy(
        backoff: Backoff(initialDelay: .milliseconds(500), maximumDelay: .seconds(30), jitter: 0)
    )
}
