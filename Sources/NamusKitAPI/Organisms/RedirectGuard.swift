import Foundation
import NamusKitCore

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
///
/// A guard for endpoints that follow no redirects (see ``Endpoint/followsRedirects``) refuses every one, so the
/// redirect's own answer becomes the request's answer.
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
    /// Whether the guard follows redirects at all, as its endpoints' ``Endpoint/followsRedirects`` says.
    private let followsRedirects: Bool

    /// Creates a guard that logs what it decides under "api.redirects": never a URL or a header's value.
    ///
    /// - Parameters:
    ///   - log: Where the guard logs.
    ///   - followsRedirects: Whether it follows redirects as the type describes; when `false`, it follows none.
    init(log: Log = .disabled, followsRedirects: Bool = true) {
        var log = log
        log.category = "api.redirects"
        self.log = log
        self.followsRedirects = followsRedirects
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard followsRedirects else {
            log.warning("Didn't follow a \(response.statusCode) redirect: the endpoint follows none")
            return nil
        }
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
