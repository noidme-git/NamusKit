/// The IDs of the packets seen lately, so a copy that comes again, by another path or after a relay, is dropped.
///
/// It keeps an ID for a lifetime, long enough that a copy coming later is dropped anyway as stale, and at most
/// `capacity` IDs, so a flood can't grow it.
struct SeenPackets: Sendable {
    private var expiries: [UInt64: Duration] = [:]
    private var order: [(id: UInt64, expiry: Duration)] = []
    private var head = 0
    let capacity: Int
    let lifetime: Duration

    init(capacity: Int, lifetime: Duration) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
    }

    var count: Int {
        expiries.count
    }

    func contains(_ id: UInt64, at now: Duration) -> Bool {
        guard let expiry = expiries[id] else { return false }
        return expiry > now
    }

    /// Notes `id`; returns false when it was seen already.
    mutating func insert(_ id: UInt64, at now: Duration) -> Bool {
        removeExpired(at: now)
        guard !contains(id, at: now) else { return false }
        let expiry = now + lifetime
        expiries[id] = expiry
        order.append((id, expiry))
        while expiries.count > capacity {
            removeOldest()
        }
        return true
    }

    mutating func removeAll() {
        expiries.removeAll()
        order.removeAll()
        head = 0
    }

    private mutating func removeExpired(at now: Duration) {
        while head < order.count, order[head].expiry <= now {
            removeOldest()
        }
    }

    private mutating func removeOldest() {
        guard head < order.count else { return }
        let oldest = order[head]
        head += 1
        if expiries[oldest.id] == oldest.expiry {
            expiries[oldest.id] = nil
        }
        if head > 1024, head * 2 > order.count {
            order.removeFirst(head)
            head = 0
        }
    }
}
