import Foundation
import NamusKitCore

extension Outbox {
    /// When the outbox sends an item again, and when it gives up on it.
    ///
    /// Until a transport accepts an item, the outbox tries it again after each try, waiting longer every time
    /// (``backoff``). A transport that couldn't send it now, or was rate limited, doesn't count against it; one that
    /// refused it does, and the item fails once the transports have refused it ``maximumAttempts`` times. Once a
    /// transport has accepted it, the outbox doesn't send it again, with two exceptions:
    ///
    /// - A transport that doesn't keep what it accepts, such as a direct link, is backed up: when no delivery receipt
    ///   comes within ``fallbackDelay``, the item goes through a transport that keeps it.
    /// - With a ``redeliveryDelay``, an item a transport keeps but no delivery receipt comes for that long is sent once
    ///   more, for a transport that drops what it holds after a while.
    ///
    /// An item that isn't delivered within its ``lifetime`` fails as expired, accepted or not.
    ///
    /// ```swift
    /// // The server keeps items for 3 days: send one more copy after 2, and give up after 5.
    /// let policy = Outbox.Policy(lifetime: .seconds(5 * 86_400), redeliveryDelay: .seconds(2 * 86_400))
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long to wait before trying an item again that no transport has accepted, as NamusKitCore's `Backoff`.
        public var backoff: Backoff

        /// How many times the transports may refuse an item before it fails as refused; values below 1 count as 1.
        ///
        /// A try counts only when a transport refused the item and none was rate limited or couldn't send it just
        /// then (``SendOutcome/unavailable``). Tries that find no transport able to carry the item don't count either:
        /// those wait, and the item fails only when it expires.
        public var maximumAttempts: Int

        /// How long after it's added an item may go undelivered before it fails as expired.
        public var lifetime: Duration

        /// How long after a transport that keeps items accepts one, with no delivery receipt, the outbox sends it
        /// once more; nil never sends it again.
        ///
        /// Set it a little shorter than the time the transport keeps items, so the new copy is in place before the
        /// old one goes.
        public var redeliveryDelay: Duration?

        /// How long to wait for a delivery receipt after a transport that doesn't keep what it accepts takes an item,
        /// before sending the item through a transport that does.
        ///
        /// When no transport keeps what it accepts, items such a transport took wait for their receipts until they
        /// expire; call ``Outbox/resend(to:)`` when a link to their destination comes back.
        public var fallbackDelay: Duration

        /// How long a transport may take to answer a send before the outbox cancels it; nil waits however long it
        /// takes.
        ///
        /// A send cancelled this way counts as ``SendOutcome/unavailable`` unless the transport says it took the item
        /// or is rate limited, and the outbox goes on to the next transport. It's a safety net for a transport that
        /// never answers, which would otherwise hold back every later item for its destination: make it longer than
        /// the transports' own time limits, and than the time a transport that paces its sends may hold one back.
        public var sendTimeout: Duration?

        /// The most items the outbox holds for one destination that no transport keeps yet; values below 1 count
        /// as 1.
        ///
        /// Adding an item beyond it pushes out the least urgent, the oldest first, which fails as evicted. That may be
        /// the new item itself, when it's less urgent than all the others. Items a transport keeps, such as those a
        /// server holds, only wait for their receipts: they don't count, and they're never pushed out.
        public var maximumItemsPerDestination: Int

        /// Creates a policy.
        ///
        /// - Parameters:
        ///   - backoff: How long to wait before trying an item again that no transport has accepted: from a second,
        ///     doubling up to five minutes, with half jitter, by default.
        ///   - maximumAttempts: How many times the transports may refuse an item before it fails.
        ///   - lifetime: How long after it's added an item may go undelivered; 7 days by default.
        ///   - redeliveryDelay: How long after a transport that keeps items accepts one, without a delivery receipt,
        ///     the outbox sends it once more; nil, the default, never does.
        ///   - fallbackDelay: How long to wait for a delivery receipt after a transport that doesn't keep items takes
        ///     one, before sending it through a transport that does.
        ///   - sendTimeout: How long a transport may take to answer a send before the outbox cancels it; 5 minutes by
        ///     default, and nil waits however long it takes.
        ///   - maximumItemsPerDestination: The most items the outbox holds for one destination that no transport
        ///     keeps yet.
        public init(
            backoff: Backoff = Backoff(initialDelay: .seconds(1), maximumDelay: .seconds(300)),
            maximumAttempts: Int = 10,
            lifetime: Duration = .seconds(7 * 86_400),
            redeliveryDelay: Duration? = nil,
            fallbackDelay: Duration = .seconds(30),
            sendTimeout: Duration? = .seconds(300),
            maximumItemsPerDestination: Int = 1_000
        ) {
            self.backoff = backoff
            self.maximumAttempts = maximumAttempts
            self.lifetime = lifetime
            self.redeliveryDelay = redeliveryDelay
            self.fallbackDelay = fallbackDelay
            self.sendTimeout = sendTimeout
            self.maximumItemsPerDestination = maximumItemsPerDestination
        }

        /// Ten refusals with a backoff from one second up to five minutes, a week to deliver, a fallback after 30
        /// seconds, no redelivery, five minutes for a transport to answer, and up to 1,000 items waiting for each
        /// destination.
        public static let standard = Policy()
    }
}

extension Duration {
    /// The duration in seconds, as a floating-point number for date arithmetic.
    var timeInterval: TimeInterval {
        let parts = components
        return Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}
