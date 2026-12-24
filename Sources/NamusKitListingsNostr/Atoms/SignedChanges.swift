import NamusKitListings
import NamusKitNostr

/// The event signed for each of the latest changes, by the change's key, so a change sent again, while it's retried
/// or after its answer was lost, sends the same event, which the relays answer `duplicate:`. It forgets the oldest
/// change past its capacity.
struct SignedChanges {
    /// How many changes it remembers.
    let capacity: Int
    private var events: [ListingWrite.ID: Event] = [:]
    private var order: [ListingWrite.ID] = []

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// The event signed for the change `key`; nil when there's none, or it was forgotten.
    subscript(key: ListingWrite.ID) -> Event? {
        events[key]
    }

    /// Remembers `event` as the change `key`'s, forgetting the oldest change when full.
    mutating func remember(_ event: Event, for key: ListingWrite.ID) {
        if events.updateValue(event, forKey: key) == nil {
            order.append(key)
        }
        while order.count > capacity {
            events[order.removeFirst()] = nil
        }
    }

    /// Forgets the change `key`'s event, so it's signed afresh if it's sent again.
    mutating func forget(_ key: ListingWrite.ID) {
        if events.removeValue(forKey: key) != nil {
            order.removeAll { $0 == key }
        }
    }
}
