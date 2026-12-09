import Foundation
import NamusKitCore

/// A step every attempt passes through on its way to the server and back, such as adding a credential or signing.
///
/// The client runs its middleware for every attempt, retries included, after the write budget and the network route
/// have let the attempt go, so what a middleware adds is fresh each time. The first middleware in the client's list
/// sees the request first and the answer last. A middleware passes the request on with `next`; it may change the
/// request before, look at the answer after, or call `next` again, for example with a renewed credential. Every call
/// to `next` reaches the server, and when the endpoint is a write, each call after the first takes a write of its own
/// from the client's ``WriteBudget``.
public protocol Middleware: Sendable {
    /// Sends a request on through the rest of the chain, and at its end to the server, and gives back the answer,
    /// whatever its status.
    typealias Next = (URLRequest) async throws(APIError) -> (Data, HTTPURLResponse)

    /// Handles one attempt.
    ///
    /// - Parameters:
    ///   - request: The request as the middleware before this one passed it on.
    ///   - next: Sends a request on through the rest of the chain.
    /// - Returns: The answer: the body and the response, usually as `next` gave them.
    /// - Throws: What `next` throws, or an ``APIError`` that says why the middleware stopped the request, such as
    ///   ``APIError/credentialUnavailable(_:)`` or ``APIError/signingFailed(_:)``.
    func intercept(_ request: URLRequest, next: Next) async throws(APIError) -> (Data, HTTPURLResponse)
}

/// Adds an `Authorization` header to every attempt with the credential in use, and when the server answers 401
/// (Unauthorized), sends the request once more with a newer credential.
///
/// The newer credential is the one in use now when it changed after the request was sent, as when another request
/// renewed it meanwhile; otherwise the middleware renews it. Renewals are shared: requests refused together cause one
/// renewal, and each is sent again with its result. Copies of a middleware share their renewals, so one middleware
/// can serve several clients.
///
/// A request stops waiting for a renewal as soon as its task is cancelled or its attempt times out. The renewal
/// itself runs to its end, so a credential the server has already replaced, such as a rotated refresh token, is never
/// dropped halfway, and the requests that follow use what it gave.
///
/// ```swift
/// let authorization = AuthorizationMiddleware.bearer {
///     try await tokens.accessToken()
/// } renew: {
///     try await tokens.refreshedAccessToken()
/// }
/// ```
public struct AuthorizationMiddleware: Middleware {
    private let credential: @Sendable () async throws -> String?
    private let log: Log

    /// The renewals this middleware and its copies share, or `nil` when it doesn't renew.
    let renewal: CredentialRenewal?

    /// Creates a middleware that sets the `Authorization` header to the value `credential` gives.
    ///
    /// - Parameters:
    ///   - credential: Gives the header's whole value in use now, such as `"Bearer abc123"`, or `nil` to send the
    ///     request as it is. It should give the same value until the credential is renewed. An error it throws fails
    ///     the request with ``APIError/credentialUnavailable(_:)`` before it's sent.
    ///   - renew: Replaces the credential after the server answers 401 and gives the new value, or `nil` to keep that
    ///     answer; afterwards, `credential` should give the new value. The request is then sent once more with it.
    ///     It runs to its end even when every request waiting for it has been cancelled or has timed out. An error it
    ///     throws fails the requests waiting for it with ``APIError/credentialUnavailable(_:)``.
    ///   - log: Where the middleware logs, under "api.authorization", refusals, renewals and the credentials it
    ///     couldn't get: never a credential.
    public init(
        credential: @escaping @Sendable () async throws -> String?,
        renew: (@Sendable () async throws -> String?)? = nil,
        log: Log = .disabled
    ) {
        self.credential = credential
        var log = log
        log.category = "api.authorization"
        self.log = log
        renewal = renew.map { CredentialRenewal(current: credential, renew: $0, log: log) }
    }

    /// A middleware that sends a bearer token (RFC 6750): `Authorization: Bearer <token>`.
    ///
    /// - Parameters:
    ///   - token: Gives the token in use now, or `nil` to send the request without one.
    ///   - renew: Replaces the token after the server answers 401 and gives the new one, or `nil` to keep that answer.
    ///   - log: Where the middleware logs, under "api.authorization": never a token.
    public static func bearer(
        token: @escaping @Sendable () async throws -> String?,
        renew: (@Sendable () async throws -> String?)? = nil,
        log: Log = .disabled
    ) -> AuthorizationMiddleware {
        AuthorizationMiddleware(
            credential: bearerCredential(token),
            renew: renew.map { bearerCredential($0) },
            log: log
        )
    }

    /// The `Authorization` value for each token `token` gives.
    private static func bearerCredential(
        _ token: @escaping @Sendable () async throws -> String?
    ) -> @Sendable () async throws -> String? {
        { try await token().map { "Bearer \($0)" } }
    }

    /// Sends `request` with the credential in use, and once more with a newer one if the server answers 401.
    ///
    /// - Parameters:
    ///   - request: The request to authorize.
    ///   - next: Sends a request on through the rest of the chain.
    public func intercept(_ request: URLRequest, next: Next) async throws(APIError) -> (Data, HTTPURLResponse) {
        let value = try await obtain("the credential in use") { try await credential() }
        if value == nil {
            log.debug("No credential in use: sending the request without one")
        }
        let answer = try await next(Self.authorizing(request, with: value))
        guard answer.1.statusCode == 401 else {
            return answer
        }
        guard let renewal else {
            log.debug("The server refused the credential, and there's no way to renew it: keeping the 401")
            return answer
        }
        log.warning("The server refused the credential: sending the request once more with a newer one")
        let newer = try await obtain("a newer credential") { try await renewal.credential(replacing: value) }
        guard let newer else {
            log.notice("Renewing gave no credential: keeping the 401")
            return answer
        }
        return try await next(Self.authorizing(request, with: newer))
    }

    /// The value `source` gives; its error, other than a cancellation, as ``APIError/credentialUnavailable(_:)``.
    private func obtain(
        _ what: StaticString,
        from source: () async throws -> String?
    ) async throws(APIError) -> String? {
        do {
            return try await source()
        } catch is CancellationError {
            log.debug("Stopped waiting for \(public: what.description): the request was cancelled")
            throw .cancelled
        } catch {
            log.error("Couldn't get \(public: what.description): \(error)")
            throw .credentialUnavailable(error)
        }
    }

    private static func authorizing(_ request: URLRequest, with value: String?) -> URLRequest {
        guard let value else { return request }
        var request = request
        request.setValue(value, forHTTPHeaderField: "Authorization")
        return request
    }
}

/// The renewals of one ``AuthorizationMiddleware`` and its copies: requests the server refused together cause one
/// renewal, and a request sent with a credential that has changed since is sent again with the current one.
///
/// Each request waits for a renewal on its own: when its task is cancelled, as when its attempt times out, it stops
/// waiting at once and nothing else changes. The renewal runs in a task of its own, which no request's cancellation
/// reaches, so it always runs to its end: cancelling a renewal halfway could lose a credential the server has already
/// replaced, such as a rotated refresh token.
actor CredentialRenewal {
    private let current: @Sendable () async throws -> String?
    private let renew: @Sendable () async throws -> String?
    private var isRenewing = false
    /// The requests waiting for the renewal running now, by their ids; empty while none runs.
    private var waiters: [UInt64: CheckedContinuation<String?, any Error>] = [:]
    private var lastWaiterID: UInt64 = 0
    private var waiterWatchers = CountWatchers()
    private var finishedCount: UInt64 = 0
    private var latest: String?
    private let log: Log

    /// Creates the renewals of a credential.
    ///
    /// - Parameters:
    ///   - current: Gives the credential in use now.
    ///   - renew: Replaces the credential and gives the new one.
    ///   - log: Where renewals are logged, under its own category: never a credential.
    init(
        current: @escaping @Sendable () async throws -> String?,
        renew: @escaping @Sendable () async throws -> String?,
        log: Log = .disabled
    ) {
        self.current = current
        self.renew = renew
        self.log = log
    }

    /// The credential to send again a request the server refused with `refused`, or `nil` to keep the refusal.
    ///
    /// It's the result of the renewal running now, if there is one. Otherwise it's the credential in use, if that
    /// changed after the refused request was sent, or the result of a renewal that finished meanwhile. Only when the
    /// refused credential is still the newest is it renewed, once for every request waiting on it.
    ///
    /// - Throws: `CancellationError` as soon as the waiting task is cancelled, or what renewing threw.
    func credential(replacing refused: String?) async throws -> String? {
        if isRenewing {
            log.debug("Waiting for the renewal running now")
            return try await waitForRenewal()
        }
        let finishedBefore = finishedCount
        let inUse = try await current()
        if let inUse, inUse != refused {
            log.debug("The credential changed since the request was sent: using the one in use")
            return inUse
        }
        if isRenewing {
            log.debug("Waiting for the renewal running now")
            return try await waitForRenewal()
        }
        if finishedCount != finishedBefore {
            log.debug("A renewal finished meanwhile: using what it gave")
            return latest
        }
        startRenewal()
        return try await waitForRenewal()
    }

    /// Returns once at least `count` requests are waiting for the renewal running now, so a test can go on only after
    /// the requests it started are waiting.
    func waitForWaiters(_ count: Int) async {
        guard waiters.count < count else { return }
        await withCheckedContinuation { waiterWatchers.add($0, for: count) }
    }

    /// Starts renewing the credential in a task of its own, which hands the outcome to the requests waiting for it.
    private func startRenewal() {
        isRenewing = true
        log.info("Renewing the credential")
        Task { [renew, weak self] in
            let outcome: Result<String?, any Error>
            do {
                outcome = .success(try await renew())
            } catch {
                outcome = .failure(error)
            }
            await self?.finishRenewal(with: outcome)
        }
    }

    /// Ends the renewal running now: keeps the credential it gave, and hands its outcome to every request waiting.
    private func finishRenewal(with outcome: Result<String?, any Error>) {
        isRenewing = false
        let waiting = waiters.values
        switch outcome {
        case .success(let renewed):
            latest = renewed
            finishedCount += 1
            log.info("Renewed the credential, for \(waiting.count) waiting request(s)")
        case .failure(let error):
            log.error("Couldn't renew the credential, for \(waiting.count) waiting request(s): \(error)")
        }
        waiters = [:]
        for waiter in waiting {
            waiter.resume(with: outcome)
        }
    }

    /// The outcome of the renewal running now, once it ends.
    ///
    /// - Throws: `CancellationError` as soon as the waiting task is cancelled; the renewal goes on without it.
    private func waitForRenewal() async throws -> String? {
        lastWaiterID &+= 1
        let id = lastWaiterID
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String?, any Error>) in
                guard !Task.isCancelled else {
                    continuation.resume(throwing: CancellationError())
                    return
                }
                waiters[id] = continuation
                waiterWatchers.resume(reaching: waiters.count)
            }
        } onCancel: {
            Task { await self.withdraw(id) }
        }
    }

    /// Stops a cancelled request waiting, if it still is.
    private func withdraw(_ id: UInt64) {
        guard let waiter = waiters.removeValue(forKey: id) else { return }
        log.debug("A cancelled request stopped waiting for the renewal; it goes on")
        waiter.resume(throwing: CancellationError())
    }
}

/// Signs every attempt: a signing function sees the request as it goes out and gives the headers to add, such as
/// a signature over its method, URL, body and a timestamp.
///
/// Put it last in the client's middleware, so it signs the request with every other change made. It runs for every
/// attempt, so a timestamp it signs is always fresh.
public struct SigningMiddleware: Middleware {
    private let sign: @Sendable (URLRequest) async throws -> [String: String]
    private let log: Log

    /// Creates a middleware that adds the headers `sign` gives.
    ///
    /// - Parameters:
    ///   - sign: Gives the header fields to add for a request; its `httpBody` holds the body's bytes. An error it
    ///     throws fails the request with ``APIError/signingFailed(_:)`` instead of sending it.
    ///   - log: Where the middleware logs, under "api.signing", what it signed and what it couldn't: never a field's
    ///     name or value.
    public init(sign: @escaping @Sendable (URLRequest) async throws -> [String: String], log: Log = .disabled) {
        self.sign = sign
        var log = log
        log.category = "api.signing"
        self.log = log
    }

    /// Sends `request` with the headers that sign it.
    ///
    /// - Parameters:
    ///   - request: The request to sign.
    ///   - next: Sends a request on through the rest of the chain.
    public func intercept(_ request: URLRequest, next: Next) async throws(APIError) -> (Data, HTTPURLResponse) {
        let fields: [String: String]
        do {
            fields = try await sign(request)
        } catch is CancellationError {
            log.debug("Stopped signing: the request was cancelled")
            throw .cancelled
        } catch {
            log.error("Couldn't sign the request: \(error)")
            throw .signingFailed(error)
        }
        log.debug("Signed the request with \(fields.count) header field(s)")
        var signed = request
        for (field, value) in fields {
            signed.setValue(value, forHTTPHeaderField: field)
        }
        return try await next(signed)
    }
}
