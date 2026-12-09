/// How far an item has got on its way to its destination.
///
/// An item moves forward through the cases in the order they're declared, which `Comparable` follows, until it's
/// delivered, read or fails. A failure isn't always the end:
///
/// - A receipt can still come after an item failed, from a copy that got there after all, and moves it on to
///   delivered or read.
/// - An item added again after it failed starts over at ``queued``, and goes on from there.
///
/// So show each ``Outbox/Update`` as it comes, rather than keeping the further of two states: an update always
/// carries the item's state now. Only receipts never go back: once delivered or read, an item stays so.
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
        /// The item wasn't delivered before it expired: by the policy's ``Outbox/Policy/lifetime``, or by the item's
        /// own ``Outbox/Item/expirationDate``.
        case expired

        /// The transports refused the item as many times as the policy's ``Outbox/Policy/maximumAttempts`` allows.
        case refused

        /// An item was added to a destination that already had the most items the policy allows, and this one was the
        /// least urgent of them, or the oldest of the least urgent (``Outbox/Policy/maximumItemsPerDestination``).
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
