/// How far an item has got on its way to its destination.
///
/// An item's state only moves forward, in the order the cases are declared, and `Comparable` follows that order, so
/// `max` keeps the further of two reports. A failure gives way to a delivery: a receipt can still come after an item
/// failed, from a copy that got there after all.
public enum DeliveryState: Sendable, Hashable, Comparable {
    /// Waiting to be sent for the first time.
    case queued

    /// Handed to a transport, and not yet accepted: being sent, or waiting to be tried again.
    case sending

    /// A transport took the item: a server holds it for the destination, or a direct link passed it on.
    case accepted

    /// The outbox gave up on the item.
    case failed(FailureReason)

    /// The destination says the item arrived.
    case delivered

    /// The destination says the item was read.
    case read

    /// Why the outbox gave up on an item.
    public enum FailureReason: Sendable, Hashable, Comparable {
        /// The item wasn't delivered before it expired: by the policy's ``Outbox/Policy/expiry``, or by the item's
        /// own ``Outbox/Item/expirationDate``.
        case expired

        /// The transports refused the item as many times as the policy's ``Outbox/Policy/maximumAttempts`` allows.
        case refused

        /// The outbox already held the most items the policy allows for the destination, and pushed this one out
        /// to make room for a newer one.
        case evicted
    }
}

extension Outbox {
    /// A change in an item's delivery state.
    public struct Update: Sendable, Hashable {
        /// The item's identifier.
        public var id: String

        /// The item's destination.
        public var destination: String

        /// The state the item is now in.
        public var state: DeliveryState

        /// Creates an update.
        public init(id: String, destination: String, state: DeliveryState) {
            self.id = id
            self.destination = destination
            self.state = state
        }
    }

    /// What a destination says it did with an item: what its delivery and read receipts report.
    public enum Receipt: Sendable, Hashable {
        /// The item arrived.
        case delivered

        /// The item was read. A read item has arrived too.
        case read

        /// The state the receipt moves an item to.
        var state: DeliveryState {
            switch self {
            case .delivered: .delivered
            case .read: .read
            }
        }
    }
}
