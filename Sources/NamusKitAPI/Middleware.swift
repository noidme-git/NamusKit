import Foundation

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
/// ```swift
/// let authorization = AuthorizationMiddleware.bearer {
///     try await tokens.accessToken()
/// } renew: {
///     try await tokens.refreshedAccessToken()
/// }
/// ```
public struct AuthorizationMiddleware: Middleware {
    private let credential: @Sendable () async throws -> String?
    private let renewal: CredentialRenewal?

    /// Creates a middleware that sets the `Authorization` header to the value `credential` gives.
    ///
    /// - Parameters:
    ///   - credential: Gives the header's whole value in use now, such as `"Bearer abc123"`, or `nil` to send the
    ///     request as it is. It should give the same value until the credential is renewed. An error it throws fails
    ///     the request with ``APIError/credentialUnavailable(_:)`` before it's sent.
    ///   - renew: Replaces the credential after the server answers 401 and gives the new value, or `nil` to keep that
    ///     answer; afterwards, `credential` should give the new value. The request is then sent once more with it.
    ///     An error it throws fails the request with ``APIError/credentialUnavailable(_:)``.
    public init(
        credential: @escaping @Sendable () async throws -> String?,
        renew: (@Sendable () async throws -> String?)? = nil
    ) {
        self.credential = credential
        renewal = renew.map { CredentialRenewal(current: credential, renew: $0) }
    }

    /// A middleware that sends a bearer token (RFC 6750): `Authorization: Bearer <token>`.
    ///
    /// - Parameters:
    ///   - token: Gives the token in use now, or `nil` to send the request without one.
    ///   - renew: Replaces the token after the server answers 401 and gives the new one, or `nil` to keep that answer.
    public static func bearer(
        token: @escaping @Sendable () async throws -> String?,
        renew: (@Sendable () async throws -> String?)? = nil
    ) -> AuthorizationMiddleware {
        AuthorizationMiddleware(credential: bearerCredential(token), renew: renew.map { bearerCredential($0) })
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
        let value = try await Self.value { try await credential() }
        let answer = try await next(Self.authorizing(request, with: value))
        guard answer.1.statusCode == 401, let renewal else {
            return answer
        }
        guard let newer = try await Self.value({ try await renewal.credential(replacing: value) }) else {
            return answer
        }
        return try await next(Self.authorizing(request, with: newer))
    }

    /// The value `source` gives; its error, other than a cancellation, as ``APIError/credentialUnavailable(_:)``.
    private static func value(_ source: () async throws -> String?) async throws(APIError) -> String? {
        do {
            return try await source()
        } catch is CancellationError {
            throw .cancelled
        } catch {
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
actor CredentialRenewal {
    private let current: @Sendable () async throws -> String?
    private let renew: @Sendable () async throws -> String?
    private var running: Task<String?, any Error>?
    private var finishedCount: UInt64 = 0
    private var latest: String?

    /// Creates the renewals of a credential.
    ///
    /// - Parameters:
    ///   - current: Gives the credential in use now.
    ///   - renew: Replaces the credential and gives the new one.
    init(
        current: @escaping @Sendable () async throws -> String?,
        renew: @escaping @Sendable () async throws -> String?
    ) {
        self.current = current
        self.renew = renew
    }

    /// The credential to send again a request the server refused with `refused`, or `nil` to keep the refusal.
    ///
    /// It's the result of the renewal running now, if there is one. Otherwise it's the credential in use, if that
    /// changed after the refused request was sent, or the result of a renewal that finished meanwhile. Only when the
    /// refused credential is still the newest is it renewed, once for every request waiting on it.
    func credential(replacing refused: String?) async throws -> String? {
        if let running {
            return try await running.value
        }
        let finishedBefore = finishedCount
        let inUse = try await current()
        if let inUse, inUse != refused {
            return inUse
        }
        if let running {
            return try await running.value
        }
        if finishedCount != finishedBefore {
            return latest
        }
        let renewal = Task { try await renew() }
        running = renewal
        defer { running = nil }
        let renewed = try await renewal.value
        latest = renewed
        finishedCount += 1
        return renewed
    }
}

/// Signs every attempt: a signing function sees the request as it goes out and gives the headers to add, such as
/// a signature over its method, URL, body and a timestamp.
///
/// Put it last in the client's middleware, so it signs the request with every other change made. It runs for every
/// attempt, so a timestamp it signs is always fresh.
public struct SigningMiddleware: Middleware {
    private let sign: @Sendable (URLRequest) async throws -> [String: String]

    /// Creates a middleware that adds the headers `sign` gives.
    ///
    /// - Parameter sign: Gives the header fields to add for a request; its `httpBody` holds the body's bytes. An error
    ///   it throws fails the request with ``APIError/signingFailed(_:)`` before it's sent.
    public init(sign: @escaping @Sendable (URLRequest) async throws -> [String: String]) {
        self.sign = sign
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
            throw .cancelled
        } catch {
            throw .signingFailed(error)
        }
        var signed = request
        for (field, value) in fields {
            signed.setValue(value, forHTTPHeaderField: field)
        }
        return try await next(signed)
    }
}
