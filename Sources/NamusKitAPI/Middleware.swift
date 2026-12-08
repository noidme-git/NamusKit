import Foundation

/// A step every attempt passes through on its way to the server and back, such as adding a credential or signing.
///
/// The client runs its middleware for every attempt, retries included, after the write budget and the network route
/// have let the attempt go, so what a middleware adds is fresh each time. The first middleware in the client's list
/// sees the request first and the answer last. A middleware passes the request on with `next`; it may change the
/// request before, look at the answer after, or call `next` again, for example with a renewed credential.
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

/// Adds an `Authorization` header to every attempt, with a credential fetched fresh for it, and renews the credential
/// once when the server answers 401 (Unauthorized).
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
    private let renew: (@Sendable () async throws -> String?)?

    /// Creates a middleware that sets the `Authorization` header to the value `credential` gives.
    ///
    /// - Parameters:
    ///   - credential: Gives the header's whole value, such as `"Bearer abc123"`, or `nil` to send the request as it
    ///     is. An error it throws fails the request with ``APIError/credentialUnavailable(_:)`` before it's sent.
    ///   - renew: Gives a new value after the server answers 401, or `nil` to keep that answer. The request is then
    ///     sent once more with the new value. Several requests can get a 401 at once, so let concurrent calls share
    ///     one renewal.
    public init(
        credential: @escaping @Sendable () async throws -> String?,
        renew: (@Sendable () async throws -> String?)? = nil
    ) {
        self.credential = credential
        self.renew = renew
    }

    /// A middleware that sends a bearer token (RFC 6750): `Authorization: Bearer <token>`.
    ///
    /// - Parameters:
    ///   - token: Gives the token, or `nil` to send the request without one.
    ///   - renew: Gives a new token after the server answers 401, or `nil` to keep that answer.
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

    /// Sends `request` with a fresh credential, and once more with a renewed one if the server answers 401.
    ///
    /// - Parameters:
    ///   - request: The request to authorize.
    ///   - next: Sends a request on through the rest of the chain.
    public func intercept(_ request: URLRequest, next: Next) async throws(APIError) -> (Data, HTTPURLResponse) {
        let value = try await Self.value(from: credential)
        let (body, response) = try await next(Self.authorizing(request, with: value))
        guard response.statusCode == 401, let renew, let renewed = try await Self.value(from: renew) else {
            return (body, response)
        }
        return try await next(Self.authorizing(request, with: renewed))
    }

    private static func value(from source: @Sendable () async throws -> String?) async throws(APIError) -> String? {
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
