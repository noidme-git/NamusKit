import Foundation

extension RelayPool {
    /// How a pool merges subscriptions.
    public struct Configuration: Sendable, Equatable {
        /// How long a merged subscription waits for the relays it waits for to send the end of their stored events,
        /// those the pool's ``RelayHealth`` doesn't rest, or every relay when they all rest, before it sends
        /// ``SubscriptionUpdate/endOfStoredEvents`` anyway, so one slow or unreachable relay doesn't hold it up.
        public var storedEventsTimeout: Duration

        /// How many event IDs each merged subscription remembers to deliver each event once.
        public var deduplicationCapacity: Int

        /// How many updates each merged subscription keeps for a reader that hasn't taken them yet.
        ///
        /// As for a single relay's ``Relay/Configuration/updateQueueCapacity``: when the reader falls this far
        /// behind, the oldest updates it hasn't taken are dropped to make room, and the pool logs how many.
        public var updateQueueCapacity: Int

        /// The most bytes one message to a relay may hold when the relay publishes no limit, as
        /// ``RelayLimits/maxMessageLength`` gives it: a larger event isn't sent to that relay.
        public var assumedMessageLength: Int

        /// How long before a relay's present time an event may be dated when the relay publishes no window, as
        /// ``RelayLimits/oldestAccepted`` gives it: an event about to be older is made again rather than sent to that
        /// relay. `nil` when an event's age is judged only by a window the relay publishes.
        public var assumedOldestAccepted: Duration?

        /// Creates a configuration.
        ///
        /// - Parameters:
        ///   - storedEventsTimeout: How long a merged subscription waits for the end of stored events of the relays
        ///     the pool's ``RelayHealth`` doesn't rest, or of every relay when they all rest; 10 seconds by default.
        ///   - deduplicationCapacity: How many event IDs each merged subscription remembers; 10,000 by default.
        ///   - updateQueueCapacity: How many updates each merged subscription keeps for its reader; 1,000 by
        ///     default.
        ///   - assumedMessageLength: The most bytes one message may hold for a relay that publishes no limit:
        ///     69,632 by default, which common relays take.
        ///   - assumedOldestAccepted: How long before a relay's present time an event may be dated for a relay that
        ///     publishes no window, as the app knows its relays keep to; none by default, so an event of any age goes
        ///     to such a relay.
        public init(
            storedEventsTimeout: Duration = .seconds(10),
            deduplicationCapacity: Int = 10_000,
            updateQueueCapacity: Int = 1_000,
            assumedMessageLength: Int = 69_632,
            assumedOldestAccepted: Duration? = nil
        ) {
            self.storedEventsTimeout = storedEventsTimeout
            self.deduplicationCapacity = deduplicationCapacity
            self.updateQueueCapacity = updateQueueCapacity
            self.assumedMessageLength = assumedMessageLength
            self.assumedOldestAccepted = assumedOldestAccepted
        }
    }
}
