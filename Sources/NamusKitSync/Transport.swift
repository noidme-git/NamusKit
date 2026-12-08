/// A way to carry outbox items to their destinations, such as a server that stores and forwards them, or a direct
/// link to a nearby device.
///
/// An ``Outbox`` tries its transports in the order it was given them: each item goes by the first one that can carry
/// it now, and falls back to the next when one refuses it or is rate limited.
///
/// ```swift
/// struct ServerTransport: Transport {
///     let server: MessageServer
///
///     func canCarry(_ item: Outbox.Item) async -> Bool {
///         await server.isConnected
///     }
///
///     func send(_ item: Outbox.Item) async -> SendOutcome {
///         switch await server.store(item.payload, id: item.id, for: item.destination) {
///         case .stored: .accepted
///         case .tooManyRequests(let wait): .rateLimited(retryAfter: wait)
///         case .failed: .refused
///         }
///     }
/// }
/// ```
public protocol Transport: Sendable {
    /// Whether the transport keeps what it accepts until it reaches its destination, as a server that stores and
    /// forwards items does. True unless the transport says otherwise.
    ///
    /// A direct link to another device is false: what it accepts is lost if the link drops before the other side
    /// takes it in. When such a transport accepts an item and no delivery receipt follows within the policy's
    /// ``Outbox/Policy/fallbackDelay``, the outbox sends the item through a transport that keeps it.
    ///
    /// The outbox reads it once, when it's created. A transport that's an actor answers from a `nonisolated` property.
    var keepsAcceptedItems: Bool { get }

    /// Whether the transport can carry `item` to its destination now: it's connected, and it reaches the
    /// destination.
    ///
    /// The outbox asks before every send, so answer from what the transport already knows, without sending anything.
    func canCarry(_ item: Outbox.Item) async -> Bool

    /// Sends `item` and says whether the transport took it.
    ///
    /// Return once the transport knows, such as when a server has answered, and return ``SendOutcome/refused`` for a
    /// send that fails in any other way. Return promptly when the task is cancelled. The outbox sends to one
    /// destination one item at a time: it never calls this for a destination while an earlier call for it is under
    /// way.
    func send(_ item: Outbox.Item) async -> SendOutcome
}

extension Transport {
    /// True: a transport keeps what it accepts unless it says otherwise.
    public var keepsAcceptedItems: Bool { true }
}

/// What a transport did with an item it was asked to send.
public enum SendOutcome: Sendable, Hashable {
    /// The transport took the item. The outbox sends it again only as its policy says: to back up a transport that
    /// doesn't keep what it accepts, or once more after a long wait without a delivery receipt.
    case accepted

    /// The transport didn't take the item. The outbox tries the next transport, and this one again after a backoff.
    case refused

    /// The transport is taking more than it may. The outbox leaves it alone for `retryAfter`, or for the backoff's
    /// first wait when that's nil, and empties its budget so that sends go on at the budget's steady rate.
    case rateLimited(retryAfter: Duration?)
}
