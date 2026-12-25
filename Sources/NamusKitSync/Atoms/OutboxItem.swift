import Foundation

extension Outbox {
    /// Something to send to one destination: a message, a receipt, an update.
    ///
    /// An item is identified by its ``id`` together with its ``destination``. Adding an item the outbox already holds
    /// does nothing, so an item is sent once however often it's added. One ID may go to several destinations, as a
    /// message to each member of a group does.
    ///
    /// ```swift
    /// let item = Outbox.Item(id: message.id, destination: contact.id, payload: encoded, priority: .high)
    /// await outbox.add(item)
    /// ```
    public struct Item: Sendable, Hashable {
        /// A stable identifier, unique among the items for one destination. The destination recognises a copy that
        /// arrives twice by it, so it never changes when an item is sent again.
        public var id: String

        /// Where the item goes, such as a person's, a device's or a group's identifier. Transports address the item
        /// by it.
        public var destination: String

        /// What the transports carry, as the app encoded it.
        ///
        /// The outbox keeps the payload as given, in memory and in its store, until the item is delivered or fails.
        /// A transport that seals what it sends to the destination's keys seals the payload as it sends it, so a copy
        /// sent again after the keys change (``Outbox/resend(to:)``) is sealed to the new ones. A payload that must
        /// never rest unsealed can be sealed before it's added instead, but a copy sent again then carries the old
        /// sealing.
        public var payload: Data

        /// How urgent the item is.
        ///
        /// A transport is handed each item with the priority of that send: the item's own, or ``Priority/low`` for
        /// another copy of an item a transport keeps already.
        public var priority: Priority

        /// When the item stops being worth delivering, or nil when only the policy's ``Policy/lifetime`` limits it.
        ///
        /// An item that isn't delivered by then fails as ``DeliveryState/FailureReason/expired``.
        public var expirationDate: Date?

        /// What the item is a version of, such as a post that can be edited, or nil, the default, for an item that
        /// replaces nothing.
        ///
        /// Adding an item with a key takes out the items for the same destination with the same key that no transport
        /// has accepted yet, as ``Outbox/cancel(_:to:)`` does, so an edit made offline goes in place of the version it
        /// edits. One whose send is under way finishes first, and is taken out after it unless a transport accepted it.
        /// The newer item is queued like any other, at its own priority.
        public var replacementKey: String?

        /// Creates an item.
        ///
        /// - Parameters:
        ///   - id: A stable identifier, unique among the items for `destination`.
        ///   - destination: Where the item goes.
        ///   - payload: What the transports carry, as the app encoded it.
        ///   - priority: How urgent the item is; ``Priority/normal`` by default.
        ///   - expirationDate: When the item stops being worth delivering, or nil for the policy's lifetime alone.
        ///   - replacementKey: What the item is a version of, so that it replaces the versions queued before it; nil,
        ///     the default, for one that replaces nothing.
        public init(
            id: String,
            destination: String,
            payload: Data,
            priority: Priority = .normal,
            expirationDate: Date? = nil,
            replacementKey: String? = nil
        ) {
            self.id = id
            self.destination = destination
            self.payload = payload
            self.priority = priority
            self.expirationDate = expirationDate
            self.replacementKey = replacementKey
        }
    }

    /// How urgent an item is.
    ///
    /// An item goes ahead of less urgent ones to the same destination that haven't been sent yet, and a transport that
    /// paces its sends lets the most urgent go first. Items of one priority to one destination are first sent in the
    /// order they were added; one a transport doesn't take is tried again later, without holding back those behind
    /// it.
    public enum Priority: Sendable, Hashable, Comparable, CaseIterable {
        /// Background work, such as an automatic update. Copies the outbox sends again of items a transport already
        /// keeps go at this priority too.
        case low

        /// Most items, such as receipts.
        case normal

        /// What someone is waiting for, such as a message they just wrote.
        case high
    }
}
