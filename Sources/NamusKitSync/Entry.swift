import Foundation

/// What identifies an item: its destination and its ID together.
struct Key: Hashable, Sendable {
    let destination: String
    let id: String

    init(destination: String, id: String) {
        self.destination = destination
        self.id = id
    }

    init(_ item: Outbox.Item) {
        self.init(destination: item.destination, id: item.id)
    }
}

/// Why an item is sent now.
enum SendReason: Sendable, Hashable {
    /// No transport has accepted it yet.
    case first
    /// A transport that doesn't keep items took it, and no delivery receipt came in time: it goes through one that
    /// does.
    case fallback
    /// A transport keeps it, and no delivery receipt came for the policy's redelivery delay: one more copy goes.
    case redelivery
    /// The app asked for another copy (``Outbox/resend(to:)``).
    case resend
}

/// An item the outbox holds, with how far it has got.
struct Entry: Sendable {
    /// The item itself.
    var item: Outbox.Item
    /// Breaks ties in the order of items added at the same moment.
    var sequence: UInt64
    /// When the item was added. Its expiry runs from here.
    var addedAt: Date
    /// Where the item is: ``DeliveryState/queued``, ``DeliveryState/sending`` or ``DeliveryState/accepted``. Items
    /// further on leave the outbox.
    var state: DeliveryState = .queued
    /// Sends the transports refused since the last acceptance.
    var attempts = 0
    /// When a transport that keeps items last took a copy that stands: a first copy, or one sent again by request.
    var heldSince: Date?
    /// When a transport that doesn't keep items last took it, while the outbox waits for its delivery receipt.
    var handedOverAt: Date?
    /// Whether the one extra copy the policy's redelivery delay calls for has gone.
    var isRedelivered = false
    /// Whether the app asked for another copy that hasn't been accepted yet.
    var isResendRequested = false

    // Kept in memory only: a relaunch tries every item at once.

    /// The moment on the outbox's timeline before which the item isn't tried again.
    var retryMark: Duration?
    /// Tries in a row that found no transport able to carry the item, for the backoff.
    var routeWaits = 0
    /// The send under way for the item, if any.
    var sendID: UInt64?

    var key: Key {
        Key(item)
    }

    /// When the item fails as expired: its expiry after it was added, or its own expiration date if that's sooner.
    func deadline(expiry: Duration) -> Date {
        let byPolicy = addedAt.addingTimeInterval(max(0, expiry.timeInterval))
        guard let expirationDate = item.expirationDate else { return byPolicy }
        return min(byPolicy, expirationDate)
    }

    /// Why the item is to be sent at `date`, or nil when it waits for a receipt or for a deadline.
    func sendReason(at date: Date, policy: Outbox.Policy) -> SendReason? {
        switch state {
        case .queued, .sending:
            return .first
        case .accepted:
            if isResendRequested {
                return .resend
            }
            guard let due = dueDate(policy: policy), date >= due else { return nil }
            return heldSince == nil ? .fallback : .redelivery
        case .failed, .delivered, .read:
            return nil
        }
    }

    /// When an accepted item is sent again if no receipt comes first: its fallback when no transport keeps it, or
    /// its redelivery when one does. Nil when there's no such time.
    func dueDate(policy: Outbox.Policy) -> Date? {
        guard state == .accepted, !isResendRequested else { return nil }
        if let heldSince {
            guard !isRedelivered, let delay = policy.redeliveryDelay else { return nil }
            return heldSince.addingTimeInterval(max(0, delay.timeInterval))
        }
        return handedOverAt?.addingTimeInterval(max(0, policy.fallbackDelay.timeInterval))
    }

    /// The priority the item goes at when sent for `reason`: its own until a transport keeps a copy, low for another
    /// copy of one that's kept.
    func priority(for reason: SendReason) -> Outbox.Priority {
        switch reason {
        case .first, .fallback: item.priority
        case .redelivery, .resend: .low
        }
    }
}
