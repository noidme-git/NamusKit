import Foundation
import NamusKitCore
import Synchronization

/// Sends requests to one HTTP API and reads the answers.
///
/// For every request the client builds the ``Endpoint``'s request under ``baseURL``. For each attempt it takes a write
/// from the ``WriteBudget`` when the endpoint is a write, asks the ``NetworkRoute`` for a session, passes the request
/// through the ``Middleware``, and sends it. When an attempt fails, the ``RetryPolicy`` decides whether to send it
/// again and how long to wait first. A 2xx answer is decoded as the endpoint's response. Every answer's body is read
/// no further than the endpoint's ``Endpoint/maximumResponseBytes``, or else the client's, 4 MiB by default, so a
/// server can't make the app buffer without bound.
///
/// When an answer redirects a request to another origin, only the header fields that describe the content asked for
/// go with it: `Accept`, `Accept-Encoding`, `Accept-Language`, `Content-Encoding`, `Content-Language`,
/// `Content-Type`, `Range`, `User-Agent` and the conditional `If-` fields. Credentials, cookies, signatures, keys and
/// every other field stay with the origin they were meant for. A redirect that would take the request's body to
/// another origin, as a 307 or a 308 does, isn't followed, nor is a redirect from `https` to plain `http`: its answer
/// becomes the request's answer. An endpoint whose ``Endpoint/followsRedirects`` is `false` follows no redirect at all.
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
    private let maximumResponseBytes: Int?
    private let writeBudget: WriteBudget?
    private let stopwatch: Stopwatch
    private let log: Log
    private let redirectGuard: RedirectGuard
    /// The guard for endpoints that follow no redirects.
    private let refusingRedirectGuard: RedirectGuard

    /// Creates a client for the API at `baseURL`.
    ///
    /// - Parameters:
    ///   - baseURL: The URL every endpoint's path goes under, an absolute `https` or `http` URL.
    ///   - route: The route requests take; by default a ``DirectRoute`` of the client's own.
    ///   - middleware: The steps every attempt passes through, in order, such as an ``AuthorizationMiddleware``.
    ///   - retryPolicy: How failed requests are retried, unless an endpoint has its own policy.
    ///   - timeout: How long one attempt may take, unless an endpoint has its own; `nil` leaves only the session's
    ///     own timeouts. The time starts once the attempt has taken its write from the budget, at once for an
    ///     endpoint that isn't a write, and runs to the end of the answer: it covers the route, the middleware, and
    ///     every request the middleware sends, including a request's wait for the budget when it's sent again. The
    ///     request fails once it passes, even when the route or a closure the app gave the middleware ignores its
    ///     cancellation.
    ///   - maximumResponseBytes: The most bytes an answer's body may hold, unless an endpoint has its own limit; 4 MiB
    ///     by default. `nil` reads a body of any length. A 2xx answer longer than this fails with
    ///     ``APIError/responseTooLarge``, as ``Endpoint/maximumResponseBytes`` says.
    ///   - writeBudget: Paces the endpoints that are writes (see ``Endpoint/isWrite``); `nil` sends them as they come.
    ///   - clock: The clock that times retries and timeouts.
    ///   - log: Where the client logs what happens to requests, under the category `api`: methods, statuses,
    ///     attempts and timings, never paths, queries, headers or bodies. Redirects are logged under
    ///     `api.redirects`.
    public init(
        baseURL: URL,
        route: some NetworkRoute = DirectRoute(),
        middleware: [any Middleware] = [],
        retryPolicy: RetryPolicy = .standard,
        timeout: Duration? = .seconds(60),
        maximumResponseBytes: Int? = 4 * 1_048_576,
        writeBudget: WriteBudget? = nil,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        self.baseURL = baseURL
        self.route = route
        self.middleware = middleware
        self.retryPolicy = retryPolicy
        self.timeout = timeout
        self.maximumResponseBytes = maximumResponseBytes
        self.writeBudget = writeBudget
        self.stopwatch = Stopwatch(clock)
        redirectGuard = RedirectGuard(log: log)
        refusingRedirectGuard = RedirectGuard(log: log, followsRedirects: false)
        var log = log
        log.category = "api"
        self.log = log
    }

    /// Sends `endpoint`'s request, retrying it as its policy allows, and decodes the answer.
    ///
    /// - Parameters:
    ///   - endpoint: What to send, and how to read the answer.
    ///   - priority: Where the request waits among writes when the client has a write budget. An endpoint that isn't
    ///     a write doesn't wait for the budget, and ignores it.
    /// - Returns: The response decoded from the 2xx answer.
    /// - Throws: An ``APIError`` saying what went wrong; after retries, how the last attempt failed.
    @concurrent
    public func send<Response>(
        _ endpoint: Endpoint<Response>,
        priority: WriteBudget.Priority = .normal
    ) async throws(APIError) -> Response {
        let request = try preparedRequest(for: endpoint)
        let policy = endpoint.retryPolicy ?? retryPolicy
        let started = stopwatch.elapsed
        var attempts = 0
        while true {
            attempts += 1
            let failure: APIError
            do throws(APIError) {
                let response = try await attempt(endpoint, request: request, priority: priority, policy: policy)
                let elapsed = stopwatch.elapsed - started
                log.info("\(public: endpoint.method) succeeded after \(attempts) attempt(s) in \(elapsed)")
                return response
            } catch {
                failure = error
            }
            let wait = try retryDelay(after: failure, attempts: attempts, of: endpoint, under: policy)
            do {
                try await stopwatch.sleep(for: wait)
            } catch {
                log.debug("\(public: endpoint.method) cancelled after \(attempts) attempt(s)")
                throw .cancelled
            }
        }
    }

    /// `endpoint`'s request under the base URL, or why it can't be sent.
    private func preparedRequest<Response>(for endpoint: Endpoint<Response>) throws(APIError) -> URLRequest {
        do throws(APIError) {
            return try endpoint.request(relativeTo: baseURL)
        } catch {
            log.error("\(public: endpoint.method) wasn't sent: \(error)")
            throw error
        }
    }

    /// Sends one attempt and reads its answer: the response from a 2xx answer, or else the failure. A 429 answer to a
    /// write also empties the write budget, for as long as the server asks.
    private func attempt<Response>(
        _ endpoint: Endpoint<Response>,
        request: URLRequest,
        priority: WriteBudget.Priority,
        policy: RetryPolicy
    ) async throws(APIError) -> Response {
        let budget = endpoint.isWrite ? writeBudget : nil
        let (body, response) = try await exchange(request, for: endpoint, budget: budget, priority: priority)
        guard (200...299).contains(response.statusCode) else {
            let failure = APIError.unacceptableStatus(response, body: body)
            if response.statusCode == 429, let budget {
                let hold = min(failure.retryAfter ?? .zero, policy.maximumRetryAfter)
                log.warning("""
                    \(public: endpoint.method) was refused as one write too many: emptying the write budget, and \
                    holding writes for \(hold)
                    """)
                await budget.exhaust(for: hold)
            }
            throw failure
        }
        return try Self.decode(body, response, for: endpoint)
    }

    /// The wait before sending a request again after `failure`, or `failure` itself, thrown, when it isn't sent again.
    private func retryDelay<Response>(
        after failure: APIError,
        attempts: Int,
        of endpoint: Endpoint<Response>,
        under policy: RetryPolicy
    ) throws(APIError) -> Duration {
        let method = endpoint.method
        guard let delay = policy.delay(
            afterAttempt: attempts,
            failure: failure,
            isIdempotent: endpoint.isIdempotent,
            randomUnit: Double.random(in: 0..<1),
            now: .now
        ) else {
            if case .cancelled = failure {
                log.debug("\(public: method) cancelled after \(attempts) attempt(s)")
            } else {
                log.error("\(public: method) failed after \(attempts) attempt(s): \(failure)")
            }
            throw failure
        }
        log.warning("\(public: method) attempt \(attempts) failed (\(failure)); retrying in \(delay)")
        return delay
    }

    /// Sends one attempt's request and gives back its answer, whatever its status.
    ///
    /// The attempt takes a write from the budget first, so the route is asked only once the request can go. Then,
    /// within `timeout`, the route gives a session and the middleware passes the request on to the session. Every
    /// request the middleware sends after the first, such as one sent again with a renewed credential, takes a write
    /// of its own, and a write whose request never left the device is given back. Each answer's body is read up to
    /// the endpoint's limit on its answer, or the client's, when there's one, and its redirects are followed as the
    /// endpoint says.
    ///
    /// Core's `Deadline` holds the work to the endpoint's timeout, or the client's, so the caller stops waiting once it
    /// passes, or once its task is cancelled, even when the route or an app's closure in the middleware ignores its
    /// cancellation. The work then ends on its own, and gives back the attempt's write as it ends, if no request
    /// reached the session.
    private func exchange<Response>(
        _ request: URLRequest,
        for endpoint: Endpoint<Response>,
        budget: WriteBudget?,
        priority: WriteBudget.Priority
    ) async throws(APIError) -> (Data, HTTPURLResponse) {
        guard !Task.isCancelled else { throw .cancelled }
        try await Self.takeWrite(from: budget, priority: priority)
        let timeout = endpoint.timeout ?? self.timeout
        let limit = endpoint.maximumResponseBytes ?? maximumResponseBytes
        let redirectGuard = endpoint.followsRedirects ? redirectGuard : refusingRedirectGuard
        let transfers = TransferCount()
        let route = route
        let middleware = middleware
        let sendOnRoute = { @Sendable () async throws(APIError) -> (Data, HTTPURLResponse) in
            do throws(APIError) {
                let session = try await route.session(for: request)
                let transfer: Send = { (request: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) in
                    if transfers.increment() > 1 {
                        try await Self.takeWrite(from: budget, priority: priority)
                    }
                    do throws(APIError) {
                        return try await Self.transfer(
                            request,
                            on: session,
                            guardedBy: redirectGuard,
                            readingAtMost: limit
                        )
                    } catch {
                        if error.requestWasNeverSent {
                            await budget?.refund()
                        }
                        throw error
                    }
                }
                return try await Self.chain(middleware, endingWith: transfer)(request)
            } catch {
                if transfers.value == 0 {
                    await budget?.refund()
                }
                throw error
            }
        }
        return try await Deadline.run(within: timeout, on: stopwatch, orThrow: APIError.init(ending:), sendOnRoute)
    }

    /// Takes a write from `budget`, if there is one, waiting as long as it takes.
    private static func takeWrite(from budget: WriteBudget?, priority: WriteBudget.Priority) async throws(APIError) {
        guard let budget else { return }
        do {
            try await budget.acquire(priority)
        } catch {
            throw .cancelled
        }
    }

    /// Sends a request on and gives back the answer, whatever its status.
    private typealias Send = @Sendable (URLRequest) async throws(APIError) -> (Data, HTTPURLResponse)

    /// The middleware, first to last, in front of `transfer`.
    private static func chain(_ middleware: [any Middleware], endingWith transfer: @escaping Send) -> Send {
        middleware.reversed().reduce(transfer) { next, step in
            { (request: URLRequest) async throws(APIError) -> (Data, HTTPURLResponse) in
                try await step.intercept(request, next: next)
            }
        }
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

}

// MARK: Reading answers

extension APIClient {
    /// Sends `request` on `session` and gives back its answer, whatever the status, following redirects as
    /// `redirectGuard` allows.
    ///
    /// With a `limit`, it stops reading the body once it's longer than that: a 2xx answer then fails with
    /// ``APIError/responseTooLarge``, and any other comes back with its body cut to `limit`, so that the middleware
    /// and the retry policy still act on its status.
    private static func transfer(
        _ request: URLRequest,
        on session: URLSession,
        guardedBy redirectGuard: RedirectGuard,
        readingAtMost limit: Int?
    ) async throws(APIError) -> (Data, HTTPURLResponse) {
        guard let limit else {
            let answer: (Data, URLResponse)
            do {
                answer = try await session.data(for: request, delegate: redirectGuard)
            } catch {
                throw APIError(transferError: error)
            }
            guard let response = answer.1 as? HTTPURLResponse else {
                throw .connectionFailed(URLError(.badServerResponse))
            }
            return (answer.0, response)
        }
        let answer: (URLSession.AsyncBytes, URLResponse)
        do {
            answer = try await session.bytes(for: request, delegate: redirectGuard)
        } catch {
            throw APIError(transferError: error)
        }
        guard let response = answer.1 as? HTTPURLResponse else {
            answer.0.task.cancel()
            throw .connectionFailed(URLError(.badServerResponse))
        }
        let (body, isCut) = try await read(answer.0, upTo: max(0, limit))
        if isCut, (200...299).contains(response.statusCode) {
            throw .responseTooLarge
        }
        return (body, response)
    }

    /// The body `bytes` bring, up to `limit` bytes, and whether there was more. Once there is, the transfer is
    /// cancelled: the download stops, and nothing past `limit` is kept.
    private static func read(
        _ bytes: URLSession.AsyncBytes,
        upTo limit: Int
    ) async throws(APIError) -> (body: Data, isCut: Bool) {
        var body: [UInt8] = []
        do {
            for try await byte in bytes {
                guard body.count < limit else {
                    bytes.task.cancel()
                    return (Data(body), true)
                }
                body.append(byte)
            }
        } catch {
            throw APIError(transferError: error)
        }
        return (Data(body), false)
    }
}

/// Counts the requests one attempt hands to the session, across the tasks the attempt runs on.
private final class TransferCount: Sendable {
    private let count = Mutex(0)

    /// The count so far.
    var value: Int {
        count.withLock { $0 }
    }

    /// Adds one, and gives the new count.
    func increment() -> Int {
        count.withLock { count in
            count += 1
            return count
        }
    }
}
