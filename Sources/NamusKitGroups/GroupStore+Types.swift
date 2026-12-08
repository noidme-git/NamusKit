import Foundation

extension GroupStore {
    /// How many old keys and waiting records a store keeps.
    public struct Limits: Sendable, Hashable {
        /// How many epochs before the current one keep their keys, so messages sealed before a rotation still open
        /// when they arrive late. A message of an older epoch throws ``GroupsError/epochTooOld``. 3 by default.
        public var maximumPreviousEpochs: Int

        /// How long an earlier epoch's key is kept once a newer epoch began, by the clock of the member who began it.
        /// 7 days by default.
        public var previousEpochLifetime: Duration

        /// The most records and keys a group keeps waiting for the records they follow. Past it, the oldest go.
        /// 1,000 by default.
        public var maximumPendingRecords: Int

        /// Creates limits.
        public init(
            maximumPreviousEpochs: Int = 3,
            previousEpochLifetime: Duration = .seconds(7 * 24 * 60 * 60),
            maximumPendingRecords: Int = 1_000
        ) {
            self.maximumPreviousEpochs = maximumPreviousEpochs
            self.previousEpochLifetime = previousEpochLifetime
            self.maximumPendingRecords = maximumPendingRecords
        }

        /// The retention these limits ask for.
        var keyRetention: KeyRetention {
            KeyRetention(
                maximumPreviousEpochs: maximumPreviousEpochs,
                previousEpochLifetimeMilliseconds: Self.milliseconds(in: previousEpochLifetime)
            )
        }

        /// The whole milliseconds in `duration`, saturating at the ends of `Int64`.
        static func milliseconds(in duration: Duration) -> Int64 {
            let (seconds, attoseconds) = duration.components
            let (wholeSeconds, secondsOverflowed) = seconds.multipliedReportingOverflow(by: 1_000)
            let (total, totalOverflowed) = wholeSeconds.addingReportingOverflow(attoseconds / 1_000_000_000_000_000)
            guard !secondsOverflowed, !totalOverflowed else { return seconds < 0 ? .min : .max }
            return total
        }
    }

    /// What creating, changing or receiving did: the group's state now, the changes that came into effect, and the
    /// data to deliver.
    public struct Report: Sendable, Hashable {
        /// The group as it is now.
        public let state: GroupState

        /// The changes that came into effect, in the order they apply: yours, or those that arrived. For a group new to
        /// you, they start with the change that made you a member. Show them as the lines a conversation prints.
        public let changes: [Change]

        /// What to deliver, each to its recipient: your changes, and a new key for the group when the store rotated
        /// it. Deliver all of them, over any transport.
        public let deliveries: [Delivery]

        /// Whether some records wait for earlier ones that haven't arrived. Ask a member to send the group's records:
        /// their store makes them with ``GroupStore/delivery(of:to:)``.
        public let isMissingRecords: Bool

        /// Creates a report, for example for a preview.
        public init(state: GroupState, changes: [Change], deliveries: [Delivery], isMissingRecords: Bool) {
            self.state = state
            self.changes = changes
            self.deliveries = deliveries
            self.isMissingRecords = isMissingRecords
        }
    }
}
