import Foundation

/// When a failed request is sent again, and how long the client waits first.
///
/// A request is sent again when its failure is likely to pass: a dropped or failed connection, a timeout, or a status
/// in ``retryableStatusCodes``. The waits grow from ``initialDelay`` by ``multiplier`` up to ``maximumDelay``, and
/// ``jitter`` makes each one random, so that many clients failing together don't all retry together. A `Retry-After`
/// header on the answer sets the shortest wait; one longer than ``maximumRetryAfter`` ends the retries.
///
/// A request that isn't idempotent (see ``Endpoint/isIdempotent``) is sent again only when the server can't have
/// acted on it: when no connection came up, or when the server refused it with 408 (Request Timeout) or 429 (Too
/// Many Requests). Anything else might make it happen twice.
public struct RetryPolicy: Sendable, Equatable {
    /// The most times a request is sent, the first time included; 1 means it's never sent again.
    public var maximumAttempts: Int

    /// The wait before the first retry, before jitter.
    public var initialDelay: Duration

    /// The longest the waits grow to, before jitter.
    public var maximumDelay: Duration

    /// How much longer each wait is than the one before; values below 1 count as 1.
    public var multiplier: Double

    /// How much of each wait is random, from 0 to 1.
    ///
    /// At 0 the client waits exactly the backoff; at 1 ("full jitter"), anywhere from no time up to the backoff; at
    /// 0.5, from half the backoff up to all of it.
    public var jitter: Double

    /// The longest wait a `Retry-After` header may ask for. When the server asks for longer, the request fails at
    /// once with its answer, and ``APIError/retryAfter`` tells the caller when to try again.
    public var maximumRetryAfter: Duration

    /// The status codes worth sending a request again for.
    public var retryableStatusCodes: Set<Int>

    /// Creates a retry policy.
    ///
    /// - Parameters:
    ///   - maximumAttempts: The most times a request is sent, the first time included.
    ///   - initialDelay: The wait before the first retry, before jitter.
    ///   - maximumDelay: The longest the waits grow to, before jitter.
    ///   - multiplier: How much longer each wait is than the one before.
    ///   - jitter: How much of each wait is random, from 0 (none) to 1 (all of it).
    ///   - maximumRetryAfter: The longest wait a `Retry-After` header may ask for.
    ///   - retryableStatusCodes: The status codes worth sending a request again for: by default 408 (Request
    ///     Timeout), 429 (Too Many Requests), 500 (Internal Server Error), 502 (Bad Gateway), 503 (Service
    ///     Unavailable) and 504 (Gateway Timeout).
    public init(
        maximumAttempts: Int = 3,
        initialDelay: Duration = .milliseconds(500),
        maximumDelay: Duration = .seconds(30),
        multiplier: Double = 2,
        jitter: Double = 1,
        maximumRetryAfter: Duration = .seconds(60),
        retryableStatusCodes: Set<Int> = [408, 429, 500, 502, 503, 504]
    ) {
        self.maximumAttempts = maximumAttempts
        self.initialDelay = initialDelay
        self.maximumDelay = maximumDelay
        self.multiplier = multiplier
        self.jitter = jitter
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
    ///   - randomUnit: A random number from 0 up to 1, for the jitter.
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
        let backoff = backoff(beforeRetry: attempts, randomUnit: randomUnit)
        guard case .unacceptableStatus(let response, _) = failure,
              let asked = RetryAfter.delay(in: response, now: now) else {
            return backoff
        }
        guard asked <= maximumRetryAfter else { return nil }
        return max(asked, backoff)
    }

    /// The exponential backoff before retry number `retry` (1 for the first), with jitter applied.
    ///
    /// - Parameters:
    ///   - retry: Which retry this is, from 1.
    ///   - randomUnit: A random number from 0 up to 1: 0 keeps the whole backoff, and values towards 1 take away up
    ///     to ``jitter`` of it.
    func backoff(beforeRetry retry: Int, randomUnit: Double) -> Duration {
        let initial = max(0, initialDelay.inSeconds)
        guard initial > 0 else { return .zero }
        let ceiling = max(0, maximumDelay.inSeconds)
        let growth = pow(multiplier.isFinite ? max(1, multiplier) : 1, Double(max(0, retry - 1)))
        var seconds = initial * growth
        if !seconds.isFinite || seconds > ceiling {
            seconds = ceiling
        }
        let spread = jitter.isFinite ? min(1, max(0, jitter)) : 0
        let unit = randomUnit.isFinite ? min(1, max(0, randomUnit)) : 0
        seconds *= 1 - spread * unit
        return .seconds(max(0, seconds))
    }
}
