import Foundation
import NamusKitCore

/// What went wrong with a request.
///
/// The cases that come before the server acts on a request (``invalidURL``, ``encodingFailed(_:)``,
/// ``credentialUnavailable(_:)``, ``signingFailed(_:)`` and ``routeUnavailable``) are safe to try again later, even
/// for a request that isn't idempotent.
///
/// An error describes itself only by its case and a status or error code, such as `APIError.unacceptableStatus 404`:
/// in a `Log` message, printed, or interpolated into a string, it writes nothing from the request or the answer.
/// Match the cases to reach the response, the body or the underlying error.
public enum APIError: Error, LoggableError, CustomStringConvertible, CustomDebugStringConvertible {
    /// The endpoint doesn't make a URL under the client's base URL: the base URL isn't an absolute `http` or `https`
    /// URL, or the path has a `.` or `..` segment or an empty interpolated value. Nothing was sent.
    case invalidURL

    /// The request body couldn't be encoded. Nothing was sent.
    case encodingFailed(any Error)

    /// The credential couldn't be had: the closure that gives it, or the one that renews it, threw.
    ///
    /// When renewing threw, the request had been sent once and refused with 401 (Unauthorized); otherwise nothing was
    /// sent. A credential closure that gives `nil` doesn't fail: the request goes without a credential.
    case credentialUnavailable(any Error)

    /// The request couldn't be signed: a ``SigningMiddleware``'s signing function threw.
    ///
    /// When it threw for a request sent again after a 401 (Unauthorized), as with a renewed credential, the request
    /// had been sent once and refused; otherwise nothing was sent.
    case signingFailed(any Error)

    /// The network route can't carry requests now, as when a private route is still starting. Nothing was sent.
    case routeUnavailable

    /// The connection failed: there was no network, the server couldn't be found or reached, or the connection
    /// dropped. The error's code says which.
    case connectionFailed(URLError)

    /// No complete answer came within the timeout.
    case timedOut

    /// The server answered with a status code outside 200–299.
    ///
    /// The response holds the status code and headers; `body` holds what the server sent, often a description of
    /// the problem, cut to the endpoint's ``Endpoint/maximumResponseBytes``, or else the client's limit.
    case unacceptableStatus(HTTPURLResponse, body: Data)

    /// The answer's body couldn't be read as the endpoint's response.
    case decodingFailed(any Error)

    /// A 2xx answer's body was longer than the endpoint's ``Endpoint/maximumResponseBytes``, or else the client's
    /// limit: the client stopped reading it there. The request isn't sent again, since the answer would be the same.
    case responseTooLarge

    /// The request was cancelled.
    case cancelled

    /// What went wrong, without anything from the request or the answer: the type and case, then the status code or
    /// the `URLError` domain and code where the case has one, such as `APIError.unacceptableStatus 404` or
    /// `APIError.connectionFailed NSURLErrorDomain -1004`.
    ///
    /// A `Log` message from NamusKitCore writes it for `\(error)`.
    public var logDescription: String {
        switch self {
        case .invalidURL: "APIError.invalidURL"
        case .encodingFailed: "APIError.encodingFailed"
        case .credentialUnavailable: "APIError.credentialUnavailable"
        case .signingFailed: "APIError.signingFailed"
        case .routeUnavailable: "APIError.routeUnavailable"
        case .connectionFailed(let error): "APIError.connectionFailed \(URLError.errorDomain) \(error.code.rawValue)"
        case .timedOut: "APIError.timedOut"
        case .unacceptableStatus(let response, _): "APIError.unacceptableStatus \(response.statusCode)"
        case .decodingFailed: "APIError.decodingFailed"
        case .responseTooLarge: "APIError.responseTooLarge"
        case .cancelled: "APIError.cancelled"
        }
    }

    /// The same as ``logDescription``: what went wrong, without anything from the request or the answer.
    public var description: String {
        logDescription
    }

    /// The same as ``logDescription``: what went wrong, without anything from the request or the answer.
    public var debugDescription: String {
        logDescription
    }

    /// The status code the server answered with, when it was outside 200–299.
    public var statusCode: Int? {
        guard case .unacceptableStatus(let response, _) = self else { return nil }
        return response.statusCode
    }

    /// How long the server asked the client to wait before sending the request again, when it said so in a
    /// `Retry-After` header.
    ///
    /// A date in the header is measured against the time in the answer's `Date` header, so the device's clock being
    /// wrong doesn't change the wait; without one, against the device's clock.
    public var retryAfter: Duration? {
        guard case .unacceptableStatus(let response, _) = self else { return nil }
        return RetryAfter.delay(in: response, now: .now)
    }
}

extension APIError {
    /// The error for a wait a `Deadline` stopped: its time limit passed, or the waiting task was cancelled.
    init(ending: Deadline.Ending) {
        switch ending {
        case .timedOut: self = .timedOut
        case .cancelled: self = .cancelled
        }
    }

    /// The error for a failed transfer: a timeout, a cancellation, or a failed connection.
    init(transferError error: any Error) {
        switch error {
        case is CancellationError:
            self = .cancelled
        case let error as URLError where error.code == .cancelled:
            self = .cancelled
        case let error as URLError where error.code == .timedOut:
            self = .timedOut
        case let error as URLError:
            self = .connectionFailed(error)
        default:
            self = .connectionFailed(URLError(.unknown))
        }
    }

    /// Whether a request that failed this way may be sent again.
    enum Retryability {
        /// Not worth sending again: it would fail the same way.
        case never
        /// Worth sending again, but the server may have acted on it, so only when sending it twice can't do harm.
        case whenIdempotent
        /// Worth sending again, and the server can't have acted on it.
        case always
    }

    /// Whether a request that failed this way may be sent again, given the status codes worth retrying.
    func retryability(retryableStatusCodes: Set<Int>) -> Retryability {
        switch self {
        case .connectionFailed(let error):
            if requestWasNeverSent {
                return .always
            }
            return Self.transientCodes.contains(error.code) ? .whenIdempotent : .never
        case .timedOut:
            return .whenIdempotent
        case .unacceptableStatus(let response, _):
            guard retryableStatusCodes.contains(response.statusCode) else { return .never }
            return Self.refusedUnprocessedStatusCodes.contains(response.statusCode) ? .always : .whenIdempotent
        case .invalidURL, .encodingFailed, .credentialUnavailable, .signingFailed, .routeUnavailable, .decodingFailed,
             .responseTooLarge, .cancelled:
            return .never
        }
    }

    /// Whether the transfer failed before the request left the device: no connection came up, so the server never
    /// saw it. NamusKitNotifications' push relay client reads it to say whether a request may have arrived.
    package var requestWasNeverSent: Bool {
        guard case .connectionFailed(let error) = self else { return false }
        return Self.codesBeforeSending.contains(error.code)
    }

    /// Failures that prove no connection came up, so the server never saw the request.
    private static let codesBeforeSending: Set<URLError.Code> = [
        .cannotFindHost, .dnsLookupFailed, .cannotConnectToHost, .notConnectedToInternet, .secureConnectionFailed
    ]

    /// Failures likely to pass, after which the server may have seen the request.
    private static let transientCodes: Set<URLError.Code> = [.networkConnectionLost, .badServerResponse]

    /// Statuses with which a server refuses a request without acting on it: 408 (Request Timeout) and 429 (Too Many
    /// Requests).
    private static let refusedUnprocessedStatusCodes: Set<Int> = [408, 429]
}

/// Reads the `Retry-After` header (RFC 9110, section 10.2.3): a number of seconds, or an HTTP date.
///
/// The one reader of the header in the package: NamusKitRealtime reads a socket's refused handshake with it too.
package enum RetryAfter {
    /// The longest wait read from a header, about 31 years: any longer one means the same, too long to wait.
    private static let longestSeconds: Double = 1_000_000_000

    /// The wait `response` asks for, or `nil` when it has no `Retry-After` header that can be read.
    ///
    /// - Parameters:
    ///   - response: The answer, to a request or to a socket's opening handshake.
    ///   - now: The device's time, used only when an HTTP date comes without a `Date` header to measure it against.
    package static func delay(in response: HTTPURLResponse, now: Date) -> Duration? {
        guard let value = response.value(forHTTPHeaderField: "Retry-After")?.trimmingCharacters(in: .whitespaces),
              !value.isEmpty else {
            return nil
        }
        if value.utf8.allSatisfy({ (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }) {
            guard let seconds = Double(value), seconds.isFinite else {
                return .seconds(longestSeconds)
            }
            return .seconds(min(seconds, longestSeconds))
        }
        let format = Date.HTTPFormatStyle()
        guard let date = try? format.parse(value) else {
            return nil
        }
        let serverNow = response.value(forHTTPHeaderField: "Date").flatMap { try? format.parse($0) } ?? now
        return .seconds(min(max(0, date.timeIntervalSince(serverNow)), longestSeconds))
    }
}
