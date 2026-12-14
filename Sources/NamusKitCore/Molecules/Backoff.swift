import Foundation

/// How long to wait before trying something again after it failed: waits that grow from ``initialDelay`` by
/// ``multiplier`` up to ``maximumDelay``, each made partly random by ``jitter``, so that many devices or tasks failing
/// together don't all try again together.
///
/// A backoff is a plain value. It takes the random number its jitter needs from the caller, so code that waits keeps a
/// random source it was given, and a test passes a fixed one and gets the same waits every time:
///
/// ```swift
/// let backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(60))
/// let wait = backoff.delay(afterFailures: failures, randomUnit: randomUnit())
/// try await stopwatch.sleep(for: wait)
/// ```
///
/// Values out of range are held in range: a multiplier below 1 counts as 1, and a jitter or a random number outside 0
/// to 1 is held to it; one that isn't finite counts as 0. A first wait of no time, or less, means no wait at all.
public struct Backoff: Sendable, Hashable {
    /// The wait after the first failure, before jitter.
    public var initialDelay: Duration

    /// The longest any wait is, before jitter: the waits grow up to it and stay there.
    public var maximumDelay: Duration

    /// How much longer each wait is than the one before; values below 1 count as 1.
    public var multiplier: Double

    /// How much of each wait is random, from 0 to 1.
    ///
    /// At 0 every wait is exactly the backoff; at 1 ("full jitter"), anywhere from no time up to the backoff; at 0.5,
    /// from half the backoff up to all of it.
    public var jitter: Double

    /// Creates a backoff.
    ///
    /// - Parameters:
    ///   - initialDelay: The wait after the first failure, before jitter.
    ///   - maximumDelay: The longest any wait is, before jitter.
    ///   - multiplier: How much longer each wait is than the one before; 2 by default.
    ///   - jitter: How much of each wait is random, from 0 (none) to 1 (all of it); 0.5 by default.
    public init(initialDelay: Duration, maximumDelay: Duration, multiplier: Double = 2, jitter: Double = 0.5) {
        self.initialDelay = initialDelay
        self.maximumDelay = maximumDelay
        self.multiplier = multiplier
        self.jitter = jitter
    }

    /// The wait before trying again after `failures` failures in a row, with jitter applied.
    ///
    /// - Parameters:
    ///   - failures: How many times in a row it has failed, from 1; fewer count as 1.
    ///   - randomUnit: A random number from 0 up to 1: 0 keeps the whole backoff, and values towards 1 take away up to
    ///     ``jitter`` of it.
    public func delay(afterFailures failures: Int, randomUnit: Double) -> Duration {
        let initial = initialDelay / .seconds(1)
        guard initial > 0 else { return .zero }
        let ceiling = max(0, maximumDelay / .seconds(1))
        let growth = multiplier.isFinite ? max(1, multiplier) : 1
        // Worked out in seconds as a double, which grows to infinity rather than overflowing a duration.
        var seconds = initial * pow(growth, Double(max(1, failures) - 1))
        if !seconds.isFinite || seconds > ceiling {
            seconds = ceiling
        }
        let spread = jitter.isFinite ? min(1, max(0, jitter)) : 0
        let unit = randomUnit.isFinite ? min(1, max(0, randomUnit)) : 0
        return .seconds(seconds * (1 - spread * unit))
    }
}
