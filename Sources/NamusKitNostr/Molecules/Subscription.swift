import Foundation

/// The events a subscription delivers, as they come: stored events first, the end of them, then new events.
///
/// Iterate it from one task. The subscription lasts while it's iterated: when the iterating task is cancelled, or
/// the subscription is dropped, the relays are told to close it. ``Relay/unsubscribe(_:)`` and
/// ``RelayPool/unsubscribe(_:)`` close it too, ending the sequence.
///
/// ```swift
/// let subscription = try await pool.subscribe(to: [Filter(kinds: [.textNote], limit: 50)])
/// for await update in subscription {
///     switch update {
///     case .event(let event, _): timeline.insert(event)
///     case .endOfStoredEvents: timeline.isLoading = false
///     case .closed(let reason, _): log(reason)
///     }
/// }
/// ```
public struct Subscription: AsyncSequence, Sendable {
    /// The subscription's ID, the same on every relay it's sent to.
    public let id: String

    /// The token of the subscribe call that made it, so closing it never closes a newer one with the same ID.
    let token: UInt64
    let updates: AsyncStream<SubscriptionUpdate>

    /// Starts iterating the updates.
    public func makeAsyncIterator() -> AsyncStream<SubscriptionUpdate>.Iterator {
        updates.makeAsyncIterator()
    }
}

/// One thing that happened to a subscription.
public enum SubscriptionUpdate: Sendable, Hashable {
    /// An event that matches the subscription's filters, from the relay at the URL: authentic, and delivered once,
    /// even when several relays send it, or one sends it again after a reconnect.
    case event(Event, relay: URL)

    /// The relays have sent every stored event that matches; what comes next is new. It comes once.
    ///
    /// A ``RelayPool`` sends it once every relay it waits for has said so or closed the subscription, or when the
    /// subscription's time limit passes first: the pool's ``RelayPool/Configuration/storedEventsTimeout``, unless it
    /// was subscribed with a limit of its own, or none. With no time limit it waits for every relay; with one, for
    /// those the pool's ``RelayHealth`` doesn't rest, or every relay when they all rest.
    case endOfStoredEvents

    /// The relay at the URL closed the subscription, or refused it, and said why; or it left a ``RelayPool``, which
    /// closed its part, with a reason that has no code. Other relays of a pool go on.
    case closed(RelayReason, relay: URL)
}

/// A set of event IDs that remembers the most recent ones, up to a capacity, so a long subscription's memory stays
/// bounded.
struct RecentEventIDs {
    private let capacity: Int
    private var members: Set<Event.ID> = []
    private var order: [Event.ID] = []
    private var oldest = 0

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// Adds `id`, forgetting the oldest one when full, and returns whether it's new.
    mutating func insert(_ id: Event.ID) -> Bool {
        guard !members.contains(id) else { return false }
        if order.count < capacity {
            order.append(id)
        } else {
            members.remove(order[oldest])
            order[oldest] = id
            oldest = (oldest + 1) % capacity
        }
        members.insert(id)
        return true
    }
}
