import Foundation
import NamusKitCore

/// When a failed request is sent again, and how long the client waits first.
///
/// A request is sent again when its failure is likely to pass: a dropped or failed connection, a timeout, or a status
/// in ``retryableStatusCodes``. The waits come from ``backoff``, NamusKitCore's `Backoff`: they grow from its first
/// wait up to its longest, and its jitter makes each one random, so that many clients failing together don't all retry
/// together. A `Retry-After` header on the answer sets the shortest wait; one longer than ``maximumRetryAfter`` ends
/// the retries.
///
/// A request that isn't idempotent (see ``Endpoint/isIdempotent``) is sent again only when the server can't have
/// acted on it: when no connection came up, or when the server refused it with 408 (Request Timeout) or 429 (Too
/// Many Requests). Anything else might make it happen twice.
public struct RetryPolicy: Sendable, Equatable {
    /// The most times a request is sent, the first time included; 1 means it's never sent again.
    public var maximumAttempts: Int

    /// The waits before each retry, the first after the first attempt fails.
    public var backoff: Backoff

    /// The longest wait a `Retry-After` header may ask for. When the server asks for longer, the request fails at
    /// once with its answer, and ``APIError/retryAfter`` tells the caller when to try again.
    public var maximumRetryAfter: Duration

    /// The status codes worth sending a request again for.
    public var retryableStatusCodes: Set<Int>

    /// Creates a retry policy.
    ///
    /// - Parameters:
    ///   - maximumAttempts: The most times a request is sent, the first time included.
    ///   - backoff: The waits before each retry: by default from half a second, doubling up to 30 seconds, each
    ///     anywhere from no time up to its whole length ("full jitter").
    ///   - maximumRetryAfter: The longest wait a `Retry-After` header may ask for.
    ///   - retryableStatusCodes: The status codes worth sending a request again for: by default 408 (Request
    ///     Timeout), 429 (Too Many Requests), 500 (Internal Server Error), 502 (Bad Gateway), 503 (Service
    ///     Unavailable) and 504 (Gateway Timeout).
    public init(
        maximumAttempts: Int = 3,
        backoff: Backoff = Backoff(initialDelay: .milliseconds(500), maximumDelay: .seconds(30), jitter: 1),
        maximumRetryAfter: Duration = .seconds(60),
        retryableStatusCodes: Set<Int> = [408, 429, 500, 502, 503, 504]
    ) {
        self.maximumAttempts = maximumAttempts
        self.backoff = backoff
        self.maximumRetryAfter = maximumRetryAfter
        self.retryableStatusCodes = retryableStatusCodes
    }

    /// Up to three attempts, waiting up to half a second and then up to a second, with full jitter.
    public static let standard = RetryPolicy()

    /// A request is sent once and never again.
    public static let never = RetryPolicy(maximumAttempts: 1)
}

extension RetryPolicy {
    /// The wait before sending a request again after `attempts` tries, the last of which ended in `failure`, or `nil`
    /// when it isn't sent again.
    ///
    /// - Parameters:
    ///   - attempts: How many times the request has been sent.
    ///   - failure: How the last attempt failed.
    ///   - isIdempotent: Whether sending the request twice has the same effect as sending it once.
    ///   - randomUnit: A random number from 0 up to 1, for the backoff's jitter.
    ///   - now: The device's time, for a `Retry-After` date that comes without a `Date` header.
    func delay(
        afterAttempt attempts: Int,
        failure: APIError,
        isIdempotent: Bool,
        randomUnit: Double,
        now: Date
    ) -> Duration? {
        guard attempts < max(1, maximumAttempts) else { return nil }
        switch failure.retryability(retryableStatusCodes: retryableStatusCodes) {
        case .never:
            return nil
        case .whenIdempotent where !isIdempotent:
            return nil
        case .whenIdempotent, .always:
            break
        }
        let wait = backoff.delay(afterFailures: attempts, randomUnit: randomUnit)
        guard case .unacceptableStatus(let response, _) = failure,
              let asked = RetryAfter.delay(in: response, now: now) else {
            return wait
        }
        guard asked <= maximumRetryAfter else { return nil }
        return max(asked, wait)
    }
}
