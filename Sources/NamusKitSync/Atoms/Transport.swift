extension Outbox {
    /// A way to carry outbox items to their destinations, such as a server that stores and forwards them, or a direct
    /// link to a nearby device.
    ///
    /// An ``Outbox`` tries its transports in the order it was given them: each item goes by the first one that can
    /// carry it now, and falls back to the next when one doesn't take it.
    ///
    /// ```swift
    /// struct ServerTransport: Outbox.Transport {
    ///     let server: MessageServer
    ///
    ///     func canCarry(_ item: Outbox.Item) async -> Bool {
    ///         await server.isConnected
    ///     }
    ///
    ///     func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
    ///         switch await server.store(item.payload, id: item.id, for: item.destination) {
    ///         case .stored: .accepted
    ///         case .invalid: .refused
    ///         case .tooManyRequests(let wait): .rateLimited(retryAfter: wait)
    ///         case .serverError, .timedOut, .cancelled: .unavailable
    ///         }
    ///     }
    /// }
    /// ```
    ///
    /// The outbox doesn't pace what it sends. A transport whose server limits how fast a client may write paces its
    /// own sends, the most urgent first by each item's ``Outbox/Item/priority``, with a budget it can share with
    /// anything else that writes to that server.
    public protocol Transport: Sendable {
        /// Whether the transport keeps what it accepts until it reaches its destination, as a server that stores and
        /// forwards items does. True unless the transport says otherwise.
        ///
        /// A direct link to another device is false: what it accepts is lost if the link drops before the other side
        /// takes it in. When such a transport accepts an item and no delivery receipt follows within the policy's
        /// ``Outbox/Policy/fallbackDelay``, the outbox sends the item through a transport that keeps it.
        ///
        /// The outbox reads it once, when it's created. A transport that's an actor answers from a `nonisolated`
        /// property.
        var keepsAcceptedItems: Bool { get }

        /// Whether the transport can carry `item` to its destination now: it's connected, and it reaches the
        /// destination.
        ///
        /// The outbox asks before every send, so answer from what the transport already knows, without sending
        /// anything.
        func canCarry(_ item: Outbox.Item) async -> Bool

        /// Sends `item` and says what came of it.
        ///
        /// The item comes with the priority of this send: its own, or ``Outbox/Priority/low`` for another copy of an
        /// item a transport keeps already. A transport that paces its sends goes by it.
        ///
        /// Return once the transport knows, such as when a server has answered. When the task is cancelled, as when
        /// the send runs past the policy's ``Outbox/Policy/sendTimeout`` or the item leaves the outbox, return
        /// promptly: ``SendOutcome/unavailable``, unless the transport took the item. The outbox sends to one
        /// destination one item at a time: it never calls this for a destination while an earlier call for it is under
        /// way.
        func send(_ item: Outbox.Item) async -> SendOutcome
    }

    /// What a transport did with an item it was asked to send.
    public enum SendOutcome: Sendable, Hashable {
        /// The transport took the item. The outbox sends it again only as its policy says: to back up a transport that
        /// doesn't keep what it accepts, or once more after a long wait without a delivery receipt.
        case accepted

        /// The transport won't take this item, such as a server that answers it's invalid or too large.
        ///
        /// The outbox tries the next transport, and this one again after a backoff. A try that ends in refusals counts
        /// towards the policy's ``Outbox/Policy/maximumAttempts``.
        case refused

        /// The transport couldn't send the item just now: the connection dropped, or the server failed or didn't
        /// answer in time.
        ///
        /// The outbox tries the next transport, and this one again after a backoff, or at once on
        /// ``Outbox/retry(for:)``. It doesn't count towards the policy's ``Outbox/Policy/maximumAttempts``: the item
        /// is tried until it expires.
        case unavailable

        /// The transport is taking more than it may. The outbox leaves it alone for `retryAfter`, or for the backoff's
        /// first wait when that's nil, and sends by the other transports meanwhile. It doesn't count towards the
        /// policy's ``Outbox/Policy/maximumAttempts``.
        case rateLimited(retryAfter: Duration?)
    }
}

extension Outbox.Transport {
    /// True: a transport keeps what it accepts unless it says otherwise.
    public var keepsAcceptedItems: Bool { true }
}
