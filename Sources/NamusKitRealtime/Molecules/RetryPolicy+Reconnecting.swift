import Foundation
import NamusKitAPI

extension RetryPolicy {
    /// The wait before the next attempt after `failures` attempts in a row have failed, with jitter applied.
    ///
    /// The waits grow from ``initialDelay`` by ``multiplier`` up to ``maximumDelay``, as they do for requests.
    ///
    /// - Parameters:
    ///   - failures: How many attempts in a row have failed, from 1.
    ///   - randomUnit: A random number from 0 up to 1: 0 keeps the whole backoff, and values towards 1 take away up
    ///     to ``jitter`` of it.
    func reconnectDelay(afterFailures failures: Int, randomUnit: Double) -> Duration {
        let initial = max(0, initialDelay / .seconds(1))
        guard initial > 0 else {
            return .zero
        }
        let ceiling = max(0, maximumDelay / .seconds(1))
        let growth = pow(multiplier.isFinite ? max(1, multiplier) : 1, Double(max(0, failures - 1)))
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
