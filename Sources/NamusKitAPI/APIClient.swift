import Foundation
import NamusKitCore

/// Sends requests to one HTTP API and reads the answers.
///
/// For every request the client builds the ``Endpoint``'s request under ``baseURL``, then for each attempt it takes a
/// write from the ``WriteBudget`` (for methods that aren't safe), asks the ``NetworkRoute`` for a session, passes the
/// request through the ``Middleware``, and sends it. When an attempt fails, the ``RetryPolicy`` decides whether to send
/// it again and how long to wait first. A 2xx answer is decoded as the endpoint's response.
///
/// ```swift
/// let client = APIClient(
///     baseURL: URL(string: "https://api.example.com/v1/")!,
///     middleware: [AuthorizationMiddleware.bearer { try await tokens.accessToken() }]
/// )
/// let profile = try await client.send(.profile(id: "42"))
/// ```
///
/// A client keeps no state between requests, so one can serve a whole app from any task. It does its work away from
/// the caller's actor, so encoding and decoding never hold up the main actor.
public final class APIClient: Sendable {
    /// The URL every endpoint's path goes under.
    public let baseURL: URL

    private let route: any NetworkRoute
    private let middleware: [any Middleware]
    private let retryPolicy: RetryPolicy
    private let timeout: Duration?
    private let writeBudget: WriteBudget?
    private let timeline: Timeline
    private let logSink: (any LogSink)?

    /// Creates a client for the API at `baseURL`.
    ///
    /// - Parameters:
    ///   - baseURL: The URL every endpoint's path goes under, an absolute `https` or `http` URL.
    ///   - route: The route requests take; by default a ``DirectRoute`` of the client's own.
    ///   - middleware: The steps every attempt passes through, in order, such as an ``AuthorizationMiddleware``.
    ///   - retryPolicy: How failed requests are retried, unless an endpoint has its own policy.
    ///   - timeout: How long one attempt may take, from the moment it's sent to the end of the answer, unless an
    ///     endpoint has its own; `nil` leaves only the session's own timeouts.
    ///   - writeBudget: Paces requests whose method isn't safe; `nil` sends them as they come.
    ///   - clock: The clock that times retries and timeouts.
    ///   - logSink: Where the client logs what happens to requests: methods, statuses, attempts and timings, never
    ///     paths, queries, headers or bodies.
    public init(
        baseURL: URL,
        route: some NetworkRoute = DirectRoute(),
        middleware: [any Middleware] = [],
        retryPolicy: RetryPolicy = .standard,
        timeout: Duration? = .seconds(60),
        writeBudget: WriteBudget? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        logSink: (any LogSink)? = nil
    ) {
        self.baseURL = baseURL
        self.route = route
        self.middleware = middleware
        self.retryPolicy = retryPolicy
        self.timeout = timeout
        self.writeBudget = writeBudget
        self.timeline = Timeline(clock)
        self.logSink = logSink
    }

    /// Sends `endpoint`'s request, retrying it as its policy allows, and decodes the answer.
    ///
    /// - Parameters:
    ///   - endpoint: What to send, and how to read the answer.
    ///   - priority: Where the request waits among writes when the client has a write budget. Requests whose method
    ///     is safe don't wait for the budget, and ignore it.
    /// - Returns: The response decoded from the 2xx answer.
    /// - Throws: An ``APIError`` saying what went wrong; after retries, how the last attempt failed.
    @concurrent
    public func send<Response>(
        _ endpoint: Endpoint<Response>,
        priority: WriteBudget.Priority = .normal
    ) async throws(APIError) -> Response {
        let request = try endpoint.request(relativeTo: baseURL)
        let policy = endpoint.retryPolicy ?? retryPolicy
        let budget = endpoint.method.isSafe ? nil : writeBudget
        let started = timeline.now
        var attempts = 0
        while true {
            attempts += 1
            let failure: APIError
            do throws(APIError) {
                let (body, response) = try await attempt(
                    request,
                    budget: budget,
                    priority: priority,
                    timeout: endpoint.timeout ?? timeout
                )
                if (200...299).contains(response.statusCode) {
                    let value = try Self.decode(body, response, for: endpoint)
                    log(.debug, "\(endpoint.method) answered \(response.statusCode) after \(attempts) attempt(s) in \(Self.seconds(timeline.now - started))")
                    return value
                }
                failure = .unacceptableStatus(response, body: body)
                if response.statusCode == 429, let budget {
                    await budget.exhaust(for: min(failure.retryAfter ?? .zero, policy.maximumRetryAfter))
                }
            } catch {
                failure = error
            }
            guard let delay = policy.delay(
                afterAttempt: attempts,
                failure: failure,
                isIdempotent: endpoint.isIdempotent,
                randomUnit: Double.random(in: 0..<1),
                now: .now
            ) else {
                if case .cancelled = failure {
                    log(.debug, "\(endpoint.method) cancelled after \(attempts) attempt(s)")
                } else {
                    log(.notice, "\(endpoint.method) failed after \(attempts) attempt(s): \(failure.logDescription)")
                }
                throw failure
            }
            log(.info, "\(endpoint.method) attempt \(attempts) failed (\(failure.logDescription)); retrying in \(Self.seconds(delay))")
            do {
                try await timeline.sleep(for: delay)
            } catch {
                log(.debug, "\(endpoint.method) cancelled after \(attempts) attempt(s)")
                throw .cancelled
            }
        }
    }

    /// Sends one attempt: a write from the budget, a session from the route, then the middleware and the transfer,
    /// cut off at `timeout`. Any status comes back as an answer.
    private func attempt(
        _ request: URLRequest,
        budget: WriteBudget?,
        priority: WriteBudget.Priority,
        timeout: Duration?
    ) async throws(APIError) -> (Data, HTTPURLResponse) {
        guard !Task.isCancelled else { throw .cancelled }
        if let budget {
            do {
                try await budget.acquire(priority)
            } catch {
                throw .cancelled
            }
        }
        let session = try await route.session(for: request)
        let send = Self.chain(middleware) { (request: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) in
            try await Self.transfer(request, on: session)
        }
        guard let timeout else {
            return try await send(request)
        }
        return try await Self.withDeadline(timeout, on: timeline) { () async throws(APIError) -> (Data, HTTPURLResponse) in
            try await send(request)
        }
    }

    /// The middleware, first to last, in front of `transfer`.
    private static func chain(
        _ middleware: [any Middleware],
        endingWith transfer: @escaping @Sendable (URLRequest) async throws(APIError) -> (Data, HTTPURLResponse)
    ) -> @Sendable (URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) {
        middleware.reversed().reduce(transfer) { next, step in
            { (request: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) in
                try await step.intercept(request, next: next)
            }
        }
    }

    /// Sends `request` on `session` and gives back its answer, whatever the status.
    private static func transfer(_ request: URLRequest, on session: URLSession) async throws(APIError) -> (Data, HTTPURLResponse) {
        let answer: (Data, URLResponse)
        do {
            answer = try await session.data(for: request, delegate: RedirectGuard())
        } catch {
            throw APIError(transferError: error)
        }
        guard let response = answer.1 as? HTTPURLResponse else {
            throw .connectionFailed(URLError(.badServerResponse))
        }
        return (answer.0, response)
    }

    /// The result of `operation`, unless `timeout` passes first: the operation is then cancelled, and the call fails
    /// with ``APIError/timedOut``.
    private static func withDeadline<Value: Sendable>(
        _ timeout: Duration,
        on timeline: Timeline,
        operation: @escaping @Sendable () async throws(APIError) -> Value
    ) async throws(APIError) -> Value {
        let result = await withTaskGroup(of: Result<Value, APIError>.self) { group in
            group.addTask {
                do throws(APIError) {
                    return .success(try await operation())
                } catch {
                    return .failure(error)
                }
            }
            group.addTask {
                do {
                    try await timeline.sleep(for: timeout)
                    return .failure(.timedOut)
                } catch {
                    return .failure(.cancelled)
                }
            }
            let first = await group.next() ?? .failure(.cancelled)
            group.cancelAll()
            return first
        }
        return try result.get()
    }

    /// The endpoint's response, read from a 2xx answer.
    private static func decode<Response>(
        _ body: Data,
        _ response: HTTPURLResponse,
        for endpoint: Endpoint<Response>
    ) throws(APIError) -> Response {
        do {
            return try endpoint.decode(body, response)
        } catch let error as APIError {
            throw error
        } catch {
            throw .decodingFailed(error)
        }
    }

    private func log(_ level: LogLevel, _ message: @autoclosure () -> String) {
        guard let logSink else { return }
        logSink.record(LogEntry(level: level, category: "api", message: message(), date: .now))
    }

    private static func seconds(_ duration: Duration) -> String {
        String(format: "%.2f s", duration.inSeconds)
    }
}
