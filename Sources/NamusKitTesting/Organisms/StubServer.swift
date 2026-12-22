import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitCoreTesting
import Synchronization

/// A fake HTTP server inside the test process: it answers with the responses a test queues, records every request,
/// and takes as long to answer as the test says, on the test's clock.
///
/// No request leaves the process. Every server has a host of its own, so tests that run in parallel never share
/// answers. Send requests to its ``baseURL`` on a session it set up: ``makeRoute()`` gives a route for an `APIClient`,
/// ``makeSession()`` a plain `URLSession`, and ``configure(_:)`` sets up a session configuration of your own.
///
/// ```swift
/// let clock = ImmediateClock()
/// let server = StubServer(responses: [.status(503), try .json(profile)])
/// let client = APIClient(baseURL: server.baseURL, route: server.makeRoute(), timeout: nil, clock: clock)
///
/// let loaded = try await client.send(.profile(id: "42"))
/// #expect(server.requests.map(\.url.path) == ["/profiles/42", "/profiles/42"])
/// ```
///
/// The server gives the queued responses in order, one for each request, and once they run out asks its `fallback`,
/// which by default answers 404 (Not Found), as a real server does for a path it doesn't know.
public final class StubServer: Sendable {
    private struct State {
        var responses: [StubResponse]
        var requests: [RecordedRequest] = []
        var requestWaiters = CountWaiters()
    }

    /// The server's host name, unique to it, under the `.test` domain that's reserved for tests.
    public let host: String

    private let state: Mutex<State>
    private let fallback: @Sendable (RecordedRequest) -> StubResponse
    /// The server's clock, which times ``StubResponse/delay``.
    private let stopwatch: Stopwatch

    /// Creates a server and makes it reachable from sessions that ``configure(_:)`` set up.
    ///
    /// - Parameters:
    ///   - responses: The answers to the first requests, in order.
    ///   - clock: The clock that times ``StubResponse/delay``: a `ManualClock` lets the test decide when a delayed
    ///     answer comes. By default an `ImmediateClock`, so nothing really sleeps and a delayed answer comes at once.
    ///   - fallback: The answer to each request once the queued responses run out, such as one picked by the
    ///     request's path; 404 (Not Found) by default.
    public init(
        responses: [StubResponse] = [],
        clock: some Clock<Duration> = ImmediateClock(),
        fallback: @escaping @Sendable (RecordedRequest) -> StubResponse = { _ in .status(404) }
    ) {
        host = "\(UUID().uuidString.lowercased()).test"
        state = Mutex(State(responses: responses))
        self.fallback = fallback
        stopwatch = Stopwatch(clock)
        StubURLProtocol.register(self)
    }

    deinit {
        StubURLProtocol.unregister(host)
    }

    /// The server's root URL, `https://<host>/`, for endpoints to go under.
    public var baseURL: URL {
        URL(string: "https://\(host)/") ?? URL(filePath: "/")
    }

    /// The requests the server has received, in the order they came.
    public var requests: [RecordedRequest] {
        state.withLock { $0.requests }
    }

    /// Adds `response` after the queued responses still to give, such as one that needs the server's own URL.
    ///
    /// - Parameter response: The answer to a later request.
    public func enqueue(_ response: StubResponse) {
        state.withLock { $0.responses.append(response) }
    }

    /// Waits until the server has received at least `count` requests, such as to be sure a request is under way before
    /// a test moves the clock or cancels it. It returns early if the waiting task is cancelled.
    ///
    /// - Parameter count: How many requests to wait for.
    /// - Returns: Every request received so far.
    @discardableResult
    public func waitForRequests(count: Int) async -> [RecordedRequest] {
        let id = state.withLock { $0.requestWaiters.makeID() }
        await CountWaiters.wait { continuation in
            state.withLock { state in
                guard !Task.isCancelled, state.requests.count < count else { return false }
                state.requestWaiters.add(continuation, id: id, count: count)
                return true
            }
        } dequeue: {
            self.state.withLock { $0.requestWaiters.remove(id) }
        }
        return requests
    }

    /// Sets up `configuration` so that its sessions' requests go to stub servers and never leave the process: a
    /// request to a host that no live stub server has fails with `URLError.cannotFindHost`.
    ///
    /// - Parameter configuration: The configuration to set up, such as the one a route hands its `configure`
    ///   closure.
    public func configure(_ configuration: URLSessionConfiguration) {
        configuration.protocolClasses = [StubURLProtocol.self]
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
    }

    /// An ephemeral session whose requests go to stub servers.
    public func makeSession() -> URLSession {
        let configuration = URLSessionConfiguration.ephemeral
        configure(configuration)
        return URLSession(configuration: configuration)
    }

    /// A direct route whose requests go to stub servers, for an `APIClient`.
    public func makeRoute() -> DirectRoute {
        DirectRoute { configuration in
            configure(configuration)
        }
    }

    /// Records `request` and gives the response for it.
    func respond(to request: RecordedRequest) -> StubResponse {
        let (queued, ready) = state.withLock { state in
            state.requests.append(request)
            let queued = state.responses.isEmpty ? nil : state.responses.removeFirst()
            return (queued, state.requestWaiters.takeReady(reaching: state.requests.count))
        }
        ready.forEach { $0.resume() }
        return queued ?? fallback(request)
    }

    /// Waits for `delay` on the server's clock.
    ///
    /// - Throws: `CancellationError` when the waiting task is cancelled.
    func sleep(for delay: Duration) async throws {
        try await stopwatch.sleep(for: delay)
    }
}
