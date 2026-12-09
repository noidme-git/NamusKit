import NamusKitMessaging
import NamusKitSync
import NamusKitUI

extension DeliveryStatus {
    /// The marks a message sent from here shows, from the delivery state NamusKitMessaging keeps for it as a whole.
    ///
    /// | `Message.deliveryState` | `DeliveryStatus` |
    /// |---|---|
    /// | `queued`, `sending` | ``pending`` |
    /// | `accepted` | ``sent`` |
    /// | `delivered` | ``delivered`` |
    /// | `read` | ``read`` |
    /// | `failed` | ``failed`` |
    ///
    /// A group message's state is its least advanced member's, so it shows delivered once every member has it, read
    /// once every member read it, and failed when it failed to reach anyone. Read follows the receipt policy the
    /// messenger applies: while read receipts aren't shared both ways, a read receipt counts as delivered.
    ///
    /// Nil for a message that came from someone else, for one deleted for everyone, whose placeholder shows no
    /// marks, and for one sent to no participant.
    ///
    /// ```swift
    /// let status = DeliveryStatus(message)   // .read
    /// ```
    public init?(_ message: Message) {
        guard !message.isDeleted, let state = message.deliveryState else { return nil }
        self.init(state)
    }

    /// The marks for one delivery state.
    private init(_ state: DeliveryState) {
        switch state {
        case .queued, .sending:
            self = .pending
        case .accepted:
            self = .sent
        case .delivered:
            self = .delivered
        case .read:
            self = .read
        case .failed:
            self = .failed
        }
    }
}
