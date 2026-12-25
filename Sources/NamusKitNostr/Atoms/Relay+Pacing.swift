import NamusKitAPI
import NamusKitCore

extension Relay {
    /// How fast a relay sends events: the size of the NamusKitAPI `WriteBudget` that each event takes a write from
    /// before it goes, and how long a publish waits for its write at most. Logins, subscriptions and their ends take
    /// no write.
    ///
    /// Relays limit how fast one sender may write, often per network address, so every device behind one address, as
    /// behind a carrier's shared address, spends the same allowance. The defaults are half of what a common relay
    /// allows one address, 60 at once and then 3 a second, leaving room for the others: 30 at once, then 1.5 a second.
    /// Waiting writes go from the most urgent to the least. Writes of `.normal` priority leave the last 3 for `.high`
    /// ones, and `.low` ones, such as bulk work and events the app publishes again, leave the last 10, so background
    /// work never holds up what a person just typed.
    ///
    /// An event the relay sends again of its own accord takes no second write: on a new socket, as it hadn't answered
    /// on the last, or once a key is accepted, after a refusal for want of credentials. It's the same publish, which
    /// took its write, and it goes at once, so an event a person typed isn't held behind a backlog after a network
    /// change.
    ///
    /// A ``RelayPool`` paces each relay no faster than the write buckets it publishes, for its network and for one key,
    /// when they're stricter (``RelayLimits/writesPerNetwork``, ``RelayLimits/writesPerKey``), from the moment it
    /// reads them: the writes already spent stay spent, and those waiting go at the new pace. When the relay refuses
    /// an event as too many (`rate-limited:`), its count is ahead of the client's: the budget empties, and every write
    /// waits the time the refusal asks for (``RelayReason/retryAfter``), or a second when it asks for none, before the
    /// budget starts to refill.
    ///
    /// A relay isn't trusted: a hold lasts at most ``maximumRetryAfter``, a bucket that refills slower than one write
    /// in that time counts as one that does, and however slowly a relay's buckets refill, however long it asks writes
    /// to wait, and however many writes wait ahead, a publish waits at most ``maximumWait`` for its write. One that
    /// waits longer ends as timed out, and sends nothing.
    public struct Pacing: Sendable, Equatable {
        /// How many events may go at once, when the budget is full; at least 1.
        public var burst: Int

        /// How many events are added back to the budget each second; more than 0.
        public var refillPerSecond: Double

        /// How many writes each priority leaves in the budget for more urgent ones, as `WriteBudget` takes them.
        public var reserves: [WriteBudget.Priority: Int]

        /// The longest the relay holds every write when it refuses one as too many (`rate-limited:`), whatever wait
        /// it asks for (``RelayReason/retryAfter``), and the longest one write takes to refill, whatever buckets the
        /// relay publishes.
        public var maximumRetryAfter: Duration

        /// The longest a publish waits for its write, from the call; one that waits longer ends as
        /// ``PublishOutcome/timedOut``, and nothing is sent.
        ///
        /// A publish then lasts at most this and ``Configuration/publishTimeout``, the wait for the relay's answer
        /// once the event has its write. Keep it above ``maximumRetryAfter``, so that a refusal as too many alone never
        /// ends the writes waiting behind it.
        public var maximumWait: Duration

        /// Creates a pacing.
        ///
        /// - Parameters:
        ///   - burst: How many events may go at once; 30 by default.
        ///   - refillPerSecond: How many events are added back each second; 1.5 by default.
        ///   - reserves: How many writes each priority leaves for more urgent ones; by default, normal writes leave 3
        ///     and low ones 10.
        ///   - maximumRetryAfter: The longest the relay holds every write when it refuses one as too many; a minute by
        ///     default.
        ///   - maximumWait: The longest a publish waits for its write; 2 minutes by default.
        public init(
            burst: Int = 30,
            refillPerSecond: Double = 1.5,
            reserves: [WriteBudget.Priority: Int] = [.normal: 3, .low: 10],
            maximumRetryAfter: Duration = .seconds(60),
            maximumWait: Duration = .seconds(120)
        ) {
            self.burst = burst
            self.refillPerSecond = refillPerSecond
            self.reserves = reserves
            self.maximumRetryAfter = maximumRetryAfter
            self.maximumWait = maximumWait
        }

        /// This pacing, no faster than a relay's bucket of `burst` writes at once that refills by `refillPerSecond` a
        /// second: the smaller burst and the slower refill of the two, with the same reserves and waits, the bucket
        /// refilling one write in ``maximumRetryAfter`` at the slowest. A bucket that can't be one, with no write or no
        /// refill, leaves the pacing as it is.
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
