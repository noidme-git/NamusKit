import Foundation

extension Outbox {
    /// Something to send to one destination: a message, a receipt, an update.
    ///
    /// An item is identified by its ``id`` together with its ``destination``. Adding an item the outbox already holds
    /// does nothing, so an item is sent once however often it's added. One ID may go to several destinations, as a
    /// message to each member of a group does.
    ///
    /// ```swift
    /// let item = Outbox.Item(id: message.id, destination: contact.id, payload: sealed, priority: .high)
    /// await outbox.add(item)
    /// ```
    public struct Item: Sendable, Hashable {
        /// A stable identifier, unique among the items for one destination. The destination recognises a copy that
        /// arrives twice by it, so it never changes when an item is sent again.
        public var id: String

        /// Where the item goes, such as a person's, a device's or a group's identifier. Transports address the item
        /// by it.
        public var destination: String

        /// What the transports carry, already encoded.
        ///
        /// A transport that seals what it sends to the destination's keys seals the payload as it sends it, so a copy
        /// sent again after the keys change (``Outbox/resend(to:)``) is sealed to the new ones.
        public var payload: Data

        /// How urgent the item is.
        public var priority: Priority

        /// When the item stops being worth delivering, or nil when only the policy's ``Policy/expiry`` limits it.
        ///
        /// An item that isn't delivered by then fails as ``DeliveryState/FailureReason/expired``.
        public var expirationDate: Date?

        /// Creates an item.
        ///
        /// - Parameters:
        ///   - id: A stable identifier, unique among the items for `destination`.
        ///   - destination: Where the item goes.
        ///   - payload: What the transports carry.
        ///   - priority: How urgent the item is; ``Priority/normal`` by default.
        ///   - expirationDate: When the item stops being worth delivering, or nil for the policy's expiry alone.
        public init(
            id: String,
            destination: String,
            payload: Data,
            priority: Priority = .normal,
            expirationDate: Date? = nil
        ) {
            self.id = id
            self.destination = destination
            self.payload = payload
            self.priority = priority
            self.expirationDate = expirationDate
        }
    }

    /// How urgent an item is.
    ///
    /// When more items are ready than the budget lets through, the most urgent go first. An item can also go ahead
    /// of less urgent ones to the same destination that haven't been sent yet. Items of one priority to one
    /// destination are first sent in the order they were added; one a transport refuses is tried again later, without
    /// holding back those behind it.
    public enum Priority: Sendable, Hashable, Comparable, CaseIterable {
        /// Background work, such as an automatic update. Copies the outbox sends again of items a transport already
        /// accepted go at this priority too.
        case low

        /// Most items, such as receipts.
        case normal

        /// What someone is waiting for, such as a message they just wrote.
        case high
    }
}
