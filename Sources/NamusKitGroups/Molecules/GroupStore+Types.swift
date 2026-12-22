import Foundation
import NamusKitIdentity

extension GroupStore {
    /// How many old keys, and how many waiting changes and keys, a store keeps for each group.
    public struct Limits: Sendable, Hashable {
        /// How many epochs before the current one keep their keys, so messages sealed before a rotation still open
        /// when they arrive late. A message of an older epoch throws ``GroupsError/epochTooOld``. 3 by default.
        public var maximumPreviousEpochs: Int

        /// How long an earlier epoch's key is kept once this store learns of a newer epoch, by its own clock. 7 days
        /// by default.
        public var previousEpochLifetime: Duration

        /// How long a message from someone who left or was taken out still opens once this store learns they're out,
        /// by its own clock: long enough for a message they sent before to arrive late, as when the removal and the
        /// message reach a device together, and no longer, so one they make later, under a key they kept, doesn't
        /// open. One hour by default.
        public var formerMemberGrace: Duration

        /// The most changes a group keeps waiting for the changes they follow. Past it, new ones go and those waiting
        /// stay. 1,000 by default.
        public var maximumPendingChanges: Int

        /// The most bytes the changes a group keeps waiting take together. Past it, new ones go and those waiting
        /// stay. 1 MiB by default.
        public var maximumPendingChangeBytes: Int

        /// The most keys a group keeps waiting for the changes that start their epochs, which wait for earlier changes
        /// themselves. Past it, new ones go; a key whose change isn't waiting goes too. 64 by default.
        public var maximumPendingKeys: Int

        /// Creates limits. A negative number or duration counts as zero.
        public init(
            maximumPreviousEpochs: Int = 3,
            previousEpochLifetime: Duration = .seconds(7 * 24 * 60 * 60),
            formerMemberGrace: Duration = .seconds(60 * 60),
            maximumPendingChanges: Int = 1_000,
            maximumPendingChangeBytes: Int = 1_048_576,
            maximumPendingKeys: Int = 64
        ) {
            self.maximumPreviousEpochs = max(0, maximumPreviousEpochs)
            self.previousEpochLifetime = max(.zero, previousEpochLifetime)
            self.formerMemberGrace = max(.zero, formerMemberGrace)
            self.maximumPendingChanges = max(0, maximumPendingChanges)
            self.maximumPendingChangeBytes = max(0, maximumPendingChangeBytes)
            self.maximumPendingKeys = max(0, maximumPendingKeys)
        }

        /// The retention these limits ask for.
        var keyRetention: KeyRetention {
            KeyRetention(
                maximumPreviousEpochs: max(0, maximumPreviousEpochs),
                previousEpochLifetimeMilliseconds: max(0, Self.milliseconds(in: previousEpochLifetime))
            )
        }

        /// How long a former member's message still opens, in whole milliseconds.
        var formerMemberGraceMilliseconds: Int64 {
            max(0, Self.milliseconds(in: formerMemberGrace))
        }

        /// How many records may wait, by these limits.
        var waitingLimit: WaitingLimit {
            WaitingLimit(count: max(0, maximumPendingChanges), byteCount: max(0, maximumPendingChangeBytes))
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

    /// What creating, changing or receiving did: the group's state now, the changes that came into effect or stopped
    /// being in effect, and the data to deliver; or an invitation to answer.
    public struct Report: Sendable, Hashable {
        /// The group as it is now; for an ``invitation``, as it would be if you accepted.
        public let state: GroupState

        /// The changes that came into effect, in the order they apply: yours, or those that arrived. For a group new to
        /// you, they start with the change that made you a member. Show them as the lines a conversation prints.
        public let changes: [Change]

        /// Changes an earlier report listed that are no longer in effect: a change made at the same time as a removal
        /// of its author, which arrived later, cancels it. Take back the lines they showed, or show that they were
        /// undone; ``GroupStore/changes(in:)`` lists every change in effect.
        public let revokedChanges: [Change]

        /// What to deliver, each to its recipient: your changes, and a new key for the group when the store rotated
        /// it. Deliver all of them, over any transport.
        public let deliveries: [Delivery]

        /// Whether some changes wait for earlier ones that haven't arrived. Ask a member for the group's history:
        /// their store makes it with ``GroupStore/makeHistoryDelivery(of:to:)``.
        public let isMissingChanges: Bool

        /// Someone added you to a group you don't hold, or back to one you'd left: the store kept nothing of it. Show
        /// it, and call ``GroupStore/accept(_:)`` to join, or drop it to decline. Nil for any other delivery.
        public let invitation: Invitation?

        /// Creates a report, for example for a preview.
        public init(
            state: GroupState,
            changes: [Change],
            revokedChanges: [Change] = [],
            deliveries: [Delivery],
            isMissingChanges: Bool,
            invitation: Invitation? = nil
        ) {
            self.state = state
            self.changes = changes
            self.revokedChanges = revokedChanges
            self.deliveries = deliveries
            self.isMissingChanges = isMissingChanges
            self.invitation = invitation
        }
    }

    /// A delivery that adds you to a group, waiting for your answer: the group as it would be, and who added you.
    ///
    /// ``GroupStore/receive(_:)`` returns one, in ``Report/invitation``, instead of keeping a group someone added you
    /// to, so the app can ask the person or check the inviter against its contacts, which may take time. Pass it to
    /// ``GroupStore/accept(_:)`` to join; to decline, drop it. It holds the delivery, sealed to you, so keep it only as
    /// long as you'd keep the delivery.
    public struct Invitation: Sendable, Hashable, Identifiable {
        /// The group as it would be if you accepted.
        public let state: GroupState

        /// The member whose change made you a member: who created the group with you, or who added you.
        public let inviter: PublicIdentity

        /// The delivery that carried it.
        let data: Data

        /// The group's identifier.
        public var id: GroupID {
            state.id
        }

        /// Creates an invitation, for example for a preview. Accepting one made this way throws, since it carries no
        /// delivery.
        public init(state: GroupState, inviter: PublicIdentity) {
            self.init(state: state, inviter: inviter, data: Data())
        }

        /// An invitation that carries `data`, the delivery it came in.
        init(state: GroupState, inviter: PublicIdentity, data: Data) {
            self.state = state
            self.inviter = inviter
            self.data = data
        }
    }
}
