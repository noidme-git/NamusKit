/// The packets taken lately, by key, so a copy that comes again, by another path or after a relay, is dropped.
///
/// It keeps a key for a lifetime, long enough that a copy coming later is dropped anyway as stale, and at most
/// `capacity` keys, so a flood can't grow it. Only packets that passed their checks go in, so packets nobody can check
/// can't push real ones out.
struct SeenPackets: Sendable {
    private var expiries: [Packet.Key: Duration] = [:]
    private var order: [(key: Packet.Key, expiry: Duration)] = []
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

    func contains(_ key: Packet.Key, at now: Duration) -> Bool {
        guard let expiry = expiries[key] else { return false }
        return expiry > now
    }

    /// Notes `key`; returns false when it was seen already.
    @discardableResult
    mutating func insert(_ key: Packet.Key, at now: Duration) -> Bool {
        removeExpired(at: now)
        guard !contains(key, at: now) else { return false }
        let expiry = now + lifetime
        expiries[key] = expiry
        order.append((key, expiry))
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
        if expiries[oldest.key] == oldest.expiry {
            expiries[oldest.key] = nil
        }
        if head > 1024, head * 2 > order.count {
            order.removeFirst(head)
            head = 0
        }
    }
}
