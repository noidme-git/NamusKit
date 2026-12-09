import NamusKitMessaging
import NamusKitUI

extension DeliveryStatus {
    /// The marks a row shows for a message sent from here, from the delivery state it shows as a whole; nil for
    /// anyone else's message, one deleted for everyone, or one that went to no one.
    ///
    /// Waiting and being sent are ``pending``, taken by a transport is ``sent``, a failure of any kind is ``failed``,
    /// and delivered and read are themselves, as NamusKitUI's table says.
    init?(of message: Message) {
        guard message.direction == .outgoing, !message.isDeleted, let state = message.deliveryState else {
            return nil
        }
        switch state {
        case .queued, .sending: self = .pending
        case .accepted: self = .sent
        case .delivered: self = .delivered
        case .read: self = .read
        case .failed: self = .failed
        }
    }
}
