import Foundation
import NamusKitAPI
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces

/// Registers watches of an area with a matcher: a server beside a relay that reads each post as it's published and,
/// when one is what a watch asks for, sends the watch's device a push, so a saved search can alert while the app is
/// closed.
///
/// ```swift
/// let registrar = AreaWatchRegistrar(endpoint: URL(string: "https://relay.example.com/watch/v1/")!, signer: owner)
/// try await registrar.register(
///     search.id,
///     cover: AreaCover(region),
///     query: AreaPostQuery(topics: ["bikes"], labels: ["free"]),
///     kinds: [30402],
///     quietPeriod: .seconds(15 * 60),
///     pushPass: pass,
///     lifetime: AreaWatchRegistrar.maximumLifetime
/// )
/// ```
///
/// - **Only what a filter needs** goes: the cover's cells, the query's topics and labels with the labels' namespace,
///   and the kinds; then the least time between two alerts, the push pass, and when the watch ends. Never the query's
///   start, its authors, or anything else the app knows.
/// - **Each request is signed.** A watch is `PUT` to its ID under the endpoint as JSON, and removed with a `DELETE`
///   there, each attempt with a NIP-98 credential (``HTTPAuthorization``) the signer makes afresh. The matcher learns
///   the signer's key, and lets only that key change or remove the watch. A key for the watches alone, rather than
///   the person's own, keeps them apart from the person's posts by key only: the matcher still sees the device's
///   network address on each request, as the relay beside it does on each post, unless the requests take a private
///   network route (the registrar's `route`), and the push relay, which opens the pass, knows the device it reaches.
/// - **A watch's requests keep their order.** Each reaches the matcher once the one asked before it for the same
///   watch is answered, so a removal never overtakes the registration it removes, and each runs to its answer even
///   when the task that asked for it is cancelled. Requests for other watches don't wait.
/// - **Answers.** `400` is ``AreaPostError/invalid(field:)``, `401` ``AreaPostError/unauthorized``, `403`
///   ``AreaPostError/refused``, `404` ``AreaPostError/unsupported`` (a removal of a watch the matcher no longer has
///   is done), `413` ``AreaPostError/tooLarge``, and `429` ``AreaPostError/rateLimited(retryAfter:)`` for the wait its
///   `Retry-After` asks; any other answer, or none, is ``AreaPostError/unavailable``, after the retries the standard
///   `RetryPolicy` allows. A signer that says no is ``AreaPostError/unauthorized``.
///
/// It writes under the category "places-nostr.watches" what came of each request, with the watch's ID redacted:
/// never its cells, topics, labels, pass, the endpoint or a key.
public actor AreaWatchRegistrar {
    /// The longest a watch lasts: 30 days. The app registers a watch again before it ends to keep it.
    public static let maximumLifetime: Duration = .seconds(30 * 86_400)

    private let client: APIClient
    private let labelNamespace: String
    private let now: @Sendable () -> Date
    private let log: Log
    /// The last request asked for each watch, until it's answered: the next one for the watch waits for its answer.
    private var lastRequests: [String: Task<Result<Void, APIError>, Never>] = [:]

    /// Creates a registrar for the watches a matcher keeps at `endpoint`.
    ///
    /// - Parameters:
    ///   - endpoint: Where the matcher keeps watches, each at its ID under it: an absolute `https` URL, such as
    ///     `https://relay.example.com/watch/v1/`.
    ///   - signer: Who signs each request's credential: the watches' owner, who alone may change or remove them.
    ///   - labelNamespace: The NIP-32 namespace the posts' labels are written under, as the feed's
    ///     ``AreaEventMapping`` writes them: "ugc" by default.
    ///   - route: The route requests take; by default a `DirectRoute` of the registrar's own.
    ///   - timeout: How long one attempt may take: 60 seconds by default, `nil` for only the session's own timeouts.
    ///   - clock: The clock that times retries and timeouts.
    ///   - now: The device's time: when credentials are signed, and when a watch's lifetime starts.
    ///   - log: Where it writes, under the category "places-nostr.watches"; the client that sends its requests writes
    ///     under "api", and the signing of their credentials under "api.signing".
    /// - Precondition: `labelNamespace` isn't empty.
    public init(
        endpoint: URL,
        signer: some NostrSigner,
        labelNamespace: String = "ugc",
        route: some NetworkRoute = DirectRoute(),
        timeout: Duration? = .seconds(60),
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        precondition(!labelNamespace.isEmpty, "A label namespace isn't empty.")
        client = APIClient(
            baseURL: endpoint,
            route: route,
            middleware: [SigningMiddleware.httpAuthorization(signedBy: signer, now: now, log: log)],
            timeout: timeout,
            clock: clock,
            log: log
        )
        self.labelNamespace = labelNamespace
        self.now = now
        var log = log
        log.category = "places-nostr.watches"
        self.log = log
    }

    /// Registers the watch `id`, or replaces it, so the matcher alerts the device to each post published in `cover`
    /// that `query` and `kinds` ask for, at most once each `quietPeriod`, until `lifetime` has passed.
    ///
    /// - Parameters:
    ///   - id: The watch's ID, the app's own, such as its saved search's: 1 to 128 bytes of UTF-8. It only has to be
    ///     unique among the signer's watches, as the matcher keeps each watch under its owner's key and its ID.
    ///   - cover: The cells a post must be filed in one of; not ``AreaCover/everywhere``, which no matcher watches.
    ///   - query: The topics and labels a post must have one of. Its start and whether it reads stored posts don't
    ///     go, as a watch is of posts still to come; a query of some people's posts isn't watched.
    ///   - kinds: The kinds of event a post may be: one at least.
    ///   - quietPeriod: The least time between two alerts, such as 15 minutes; zero for an alert for each post. One as
    ///     long as the lifetime, or longer, means a single alert.
    ///   - pushPass: Where the matcher sends the alerts: a pass sealed to its push relay, which goes unread; not empty.
    ///   - lifetime: How long the watch lasts, up to ``maximumLifetime``.
    /// - Throws: Before anything is sent, ``AreaPostError/invalid(field:)`` naming `id` for an ID that isn't 1 to 128
    ///   bytes or that a URL's path can't carry, such as `..`, `kinds` for none, `lifetime` for one of zero or past
    ///   ``maximumLifetime``, `quietPeriod` for one below zero, or `pushPass` for an empty one, and
    ///   ``AreaPostError/unsupported`` for a cover of everywhere or a query of some people's posts; then what the
    ///   matcher's answer means, as the type's documentation says.
    public func register( // swiftlint:disable:this function_parameter_count - a watch's parts, each its own
        _ id: String,
        cover: AreaCover,
        query: AreaPostQuery,
        kinds: Set<Event.Kind>,
        quietPeriod: Duration,
        pushPass: Data,
        lifetime: Duration
    ) async throws(AreaPostError) {
        let watch: Watch
        do throws(AreaPostError) {
            try Self.check(id)
            watch = try Watch(
                cover: cover,
                query: query,
                kinds: kinds,
                labelNamespace: labelNamespace,
                quietPeriod: quietPeriod,
                pushPass: pushPass,
                lifetime: lifetime,
                now: now()
            )
        } catch {
            log.warning("Didn't register watch \(redacted: id): \(error)")
            throw error
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let endpoint = Endpoint<Void>(method: .put, path: "\(id)", body: .json(watch, encoder: encoder))
        if case .failure(let error) = await send(endpoint, for: id) {
            let failure = Self.error(error, now: now())
            log.warning("Couldn't register watch \(redacted: id): \(error), \(failure)")
            throw failure
        }
        log.info("Registered watch \(redacted: id)")
    }

    /// Removes the watch `id`, so the matcher alerts no more for it and forgets it. A watch the matcher no longer has,
    /// as one past its lifetime, is removed already.
    ///
    /// - Parameter id: The watch's ID, as it was registered.
    /// - Throws: ``AreaPostError/invalid(field:)`` naming `id` for an ID no watch can have, before anything is sent;
    ///   then what the matcher's answer means, as the type's documentation says.
    public func unregister(_ id: String) async throws(AreaPostError) {
        do throws(AreaPostError) {
            try Self.check(id)
        } catch {
            log.warning("Didn't unregister watch \(redacted: id): \(error)")
            throw error
        }
        switch await send(Endpoint<Void>(method: .delete, path: "\(id)"), for: id) {
        case .success:
            log.info("Unregistered watch \(redacted: id)")
        case .failure(let error) where error.statusCode == 404:
            log.info("Unregistered watch \(redacted: id), which the matcher no longer had")
        case .failure(let error):
            let failure = Self.error(error, now: now())
            log.warning("Couldn't unregister watch \(redacted: id): \(error), \(failure)")
            throw failure
        }
    }

    /// Sends `endpoint`'s request for the watch `id` once the request asked before it for the watch is answered, and
    /// gives its answer; the request runs to its answer even when the task that asked for it is cancelled.
    private func send(_ endpoint: Endpoint<Void>, for id: String) async -> Result<Void, APIError> {
        let before = lastRequests[id]
        let request = Task { [client] () -> Result<Void, APIError> in
            _ = await before?.value
            do throws(APIError) {
                try await client.send(endpoint)
                return .success(())
            } catch {
                return .failure(error)
            }
        }
        lastRequests[id] = request
        let answer = await request.value
        if lastRequests[id] == request {
            lastRequests[id] = nil
        }
        return answer
    }

    /// Refuses an ID no watch can have: one that isn't 1 to 128 bytes of UTF-8, as every identifier the kits send.
    private static func check(_ id: String) throws(AreaPostError) {
        guard IdentifierLimits.wire.admits(id) else {
            throw .invalid(field: "id")
        }
    }

    /// What a failed request means: a signer's failure as the kit reads it everywhere, an ID a URL's path can't carry
    /// as invalid, and the matcher's answer as the type's documentation says.
    private static func error(_ error: APIError, now: Date) -> AreaPostError {
        switch error {
        case .signingFailed(let failure): AreaPostError(failure: failure)
        case .invalidURL: .invalid(field: "id")
        case .unacceptableStatus(let response, _): Self.error(answering: response, now: now)
        default: .unavailable
        }
    }

    /// What the matcher's answer outside 2xx means, as the type's documentation says; `now` measures a `Retry-After`
    /// date that comes without the answer's own `Date`.
    private static func error(answering response: HTTPURLResponse, now: Date) -> AreaPostError {
        switch response.statusCode {
        case 400: .invalid(field: nil)
        case 401: .unauthorized
        case 403: .refused
        case 404: .unsupported
        case 413: .tooLarge
        case 429: .rateLimited(retryAfter: RetryAfter.delay(in: response, now: now))
        default: .unavailable
        }
    }
}

/// A watch as the matcher keeps it, in the JSON its registration carries, its keys sorted: what a filter needs, how
/// often to alert, where to, and until when.
private struct Watch: Encodable, Sendable {
    /// The cells a post must be filed in one of, in the cover's order.
    let cells: [String]
    /// When the watch ends, in whole seconds since 1970.
    let expires: Int
    /// The kinds of event a post may be, in order.
    let kinds: [Int]
    /// The NIP-32 namespace of the labels.
    let labelNamespace: String
    /// The labels a post must have one of, in order; none for any.
    let labels: [String]
    /// The sealed push pass, in base64.
    let pass: String
    /// The least time between two alerts, in whole seconds, rounded up.
    let quietPeriodSeconds: Int
    /// The topics a post must have one of, in order; none for any.
    let topics: [String]

    /// The watch of what `query`, `kinds` and `cover` ask for, from `now` for `lifetime`, or why there's none.
    init(
        cover: AreaCover,
        query: AreaPostQuery,
        kinds: Set<Event.Kind>,
        labelNamespace: String,
        quietPeriod: Duration,
        pushPass: Data,
        lifetime: Duration,
        now: Date
    ) throws(AreaPostError) {
        guard !cover.isEverywhere, query.authors == nil else {
            throw .unsupported
        }
        guard !kinds.isEmpty else {
            throw .invalid(field: "kinds")
        }
        guard lifetime > .zero, lifetime <= AreaWatchRegistrar.maximumLifetime else {
            throw .invalid(field: "lifetime")
        }
        guard quietPeriod >= .zero else {
            throw .invalid(field: "quietPeriod")
        }
        guard !pushPass.isEmpty else {
            throw .invalid(field: "pushPass")
        }
        cells = cover.cells.map(\.rawValue)
        expires = Int(now.addingTimeInterval(lifetime.timeInterval).timeIntervalSince1970.rounded(.down))
        self.kinds = kinds.map(\.rawValue).sorted()
        self.labelNamespace = labelNamespace
        labels = query.labels.sorted()
        pass = pushPass.base64EncodedString()
        quietPeriodSeconds = Int(min(quietPeriod, lifetime).timeInterval.rounded(.up))
        topics = query.topics.sorted()
    }
}
