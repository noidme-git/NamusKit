import NamusKitAPI
import NamusKitCore

extension Relay {
    /// How fast a relay sends events: the size of the NamusKitAPI `WriteBudget` that each event takes a write from
    /// before it goes.
    ///
    /// Relays limit how fast one sender may write, often per network address, so every device behind one address, as
    /// behind a carrier's shared address, spends the same allowance. The defaults are half of what a common relay
    /// allows one address, 60 at once and then 3 a second, leaving room for the others: 30 at once, then 1.5 a second.
    /// Writes of `.normal` priority leave the last 3 for `.high` ones, and `.low` ones, such as bulk work and events
    /// sent again, leave the last 10, so background work never holds up what a person just typed.
    ///
    /// A ``RelayPool`` paces each relay no faster than the write buckets it publishes, for its network and for one key,
    /// when they're stricter (``RelayLimits/writesPerNetwork``, ``RelayLimits/writesPerKey``). A relay isn't trusted,
    /// so what it asks never makes a write wait longer than ``maximumRetryAfter``: a bucket that refills slower counts
    /// as one that refills one write in that time.
    public struct Pacing: Sendable, Equatable {
        /// How many events may go at once, when the budget is full; at least 1.
        public var burst: Int

        /// How many events are added back to the budget each second; more than 0.
        public var refillPerSecond: Double

        /// How many writes each priority leaves in the budget for more urgent ones, as `WriteBudget` takes them.
        public var reserves: [WriteBudget.Priority: Int]

        /// The longest the relay holds every write when it refuses one as too many (`rate-limited:`), whatever wait
        /// it asks for (``RelayReason/retryAfter``), and the longest a write the budget has room for waits for a
        /// refill, whatever buckets the relay publishes.
        public var maximumRetryAfter: Duration

        /// Creates a pacing.
        ///
        /// - Parameters:
        ///   - burst: How many events may go at once; 30 by default.
        ///   - refillPerSecond: How many events are added back each second; 1.5 by default.
        ///   - reserves: How many writes each priority leaves for more urgent ones; by default, normal writes leave 3
        ///     and low ones 10.
        ///   - maximumRetryAfter: The longest the relay holds every write when it refuses one as too many; a minute by
        ///     default.
        public init(
            burst: Int = 30,
            refillPerSecond: Double = 1.5,
            reserves: [WriteBudget.Priority: Int] = [.normal: 3, .low: 10],
            maximumRetryAfter: Duration = .seconds(60)
        ) {
            self.burst = burst
            self.refillPerSecond = refillPerSecond
            self.reserves = reserves
            self.maximumRetryAfter = maximumRetryAfter
        }

        /// This pacing, no faster than a relay's bucket of `burst` writes at once that refills by `refillPerSecond` a
        /// second: the smaller burst and the slower refill of the two, with the same reserves, the bucket refilling one
        /// write in ``maximumRetryAfter`` at the slowest. A bucket that can't be one, with no write or no refill,
        /// leaves the pacing as it is.
        func limited(toBurst burst: Int, refillPerSecond: Double) -> Pacing {
            guard burst >= 1, refillPerSecond > 0, refillPerSecond.isFinite else { return self }
            var limited = self
            limited.burst = min(self.burst, burst)
            let slowest = 1 / maximumRetryAfter.timeInterval
            limited.refillPerSecond = min(self.refillPerSecond, max(refillPerSecond, slowest))
            return limited
        }
    }
}
