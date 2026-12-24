import Foundation
import NamusKitCore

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
    /// Where the item comes in the order items were added, which carries over relaunches: items of one priority to
    /// one destination are first sent in this order, the oldest of the least urgent is the first pushed out, and of
    /// the versions of one thing the last replaces the others. One counted before the saved items were loaded is only
    /// its place among that run's items, until the load places it; see ``isAddedBeforeLoading``.
    var sequence: UInt64
    /// When the item was added. Its lifetime runs from here.
    var addedAt: Date
    /// Where the item is: ``DeliveryState/queued``, ``DeliveryState/sending`` or ``DeliveryState/accepted``. Items
    /// further on leave the outbox.
    var state: DeliveryState = .queued
    /// Tries since the last acceptance that ended in refusals: they count towards the policy's most attempts.
    var attempts = 0
    /// When a transport that keeps items last took a copy that stands: a first copy, or one sent again by request.
    var heldSince: Date?
    /// When a transport that doesn't keep items last took it, while the outbox waits for its delivery receipt.
    var handedOverAt: Date?
    /// Whether the one extra copy the policy's redelivery delay calls for has gone.
    var isRedelivered = false
    /// Whether the app asked for another copy that hasn't been accepted yet.
    var isResendRequested = false
    /// Whether the item was added before the outbox loaded what earlier runs saved, so its ``sequence`` counts only
    /// among the items added before that load, from 0. The load that takes it in places it after the items it finds
    /// saved without this mark, and saves it without the mark; a run that ends before loading saves it with the mark.
    var isAddedBeforeLoading = false

    // Kept in memory only: a relaunch tries every item at once.

    /// The moment on the outbox's stopwatch before which the item isn't tried again.
    var retryMark: Duration?
    /// Whether ``retryMark`` is the backoff after a refusal, which ``Outbox/retry(for:)`` leaves in place: each try
    /// it allows counts towards the policy's most attempts.
    var isBackingOffAfterRefusal = false
    /// Tries in a row that didn't count as attempts: no transport could carry the item, or one couldn't send it just
    /// then. They lengthen the backoff.
    var missedTries = 0
    /// The send under way for the item, if any.
    var sendID: UInt64?
    /// Whether the app asked for another copy while ``sendID``'s send was under way, which may carry what the
    /// request replaces, such as a payload sealed to keys that have changed.
    var isResendRequestedDuringSend = false

    var key: Key {
        Key(item)
    }

    /// Whether a transport that keeps what it accepts holds the item, so it waits only for its receipts.
    var isKept: Bool {
        state == .accepted && heldSince != nil
    }

    /// When the item fails as expired: its lifetime after it was added, or its own expiration date if that's sooner.
    func deadline(lifetime: Duration) -> Date {
        let byPolicy = addedAt.addingTimeInterval(max(0, lifetime.timeInterval))
        guard let expirationDate = item.expirationDate else { return byPolicy }
        return min(byPolicy, expirationDate)
    }

    /// Clears the waits a request to send again cuts short, and asks for another copy when one went, or may be going,
    /// to a transport already.
    ///
    /// - Returns: Whether the saved part of the entry changed.
    mutating func requestResend() -> Bool {
        retryMark = nil
        isBackingOffAfterRefusal = false
        missedTries = 0
        if sendID != nil {
            isResendRequestedDuringSend = true
        }
        guard state == .accepted || sendID != nil, !isResendRequested else { return false }
        isResendRequested = true
        return true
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
        case .redelivery: .low
        case .resend: isKept ? .low : item.priority
        }
    }
}
