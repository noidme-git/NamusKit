import NamusKitIdentity

/// The packets taken lately, by key, so a copy that comes again, by another path or after a relay, is dropped.
///
/// It keeps a key for a lifetime, long enough that a copy coming later is dropped anyway as stale, and at most
/// `capacity` keys, so a flood can't grow it. Only packets that passed their checks go in, so packets nobody can check
/// can't push real ones out. Each key is noted with the identity that signed its packet, and when the set is full the
/// oldest key of an identity holding the most goes first: one sender flooding signed packets pushes out its own keys,
/// not those of others, so it can't make a packet it captured from someone else new again. The signer is the
/// identity, not the peer ID in the key, since a peer may take a new peer ID with every announce.
struct SeenPackets: Sendable {
    private struct Entry: Sendable {
        var key: Packet.Key
        var signer: Fingerprint
        var expiry: Duration
        /// Tells this insertion from an earlier one of the same key, already gone.
        var serial: UInt64
    }

    private var present: [Packet.Key: Entry] = [:]
    /// Every insertion, oldest first, for expiry; an entry no longer present is skipped.
    private var order = FIFO<Entry>()
    /// The present entries of each signer, oldest first.
    private var bySigner: [Fingerprint: FIFO<Entry>] = [:]
    /// The signers holding each number of keys, and the largest such number.
    private var signersByCount: [Int: Set<Fingerprint>] = [:]
    private var largestCount = 0
    private var nextSerial: UInt64 = 0
    let capacity: Int
    let lifetime: Duration

    init(capacity: Int, lifetime: Duration) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
    }

    var count: Int {
        present.count
    }

    func contains(_ key: Packet.Key, at now: Duration) -> Bool {
        guard let entry = present[key] else { return false }
        return entry.expiry > now
    }

    /// Notes `key`, of a packet `signer` signed; returns false when it was seen already.
    @discardableResult
    mutating func insert(_ key: Packet.Key, signedBy signer: Fingerprint, at now: Duration) -> Bool {
        removeExpired(at: now)
        guard !contains(key, at: now) else { return false }
        let entry = Entry(key: key, signer: signer, expiry: now + lifetime, serial: nextSerial)
        nextSerial += 1
        present[key] = entry
        order.append(entry)
        let held = bySigner[signer]?.count ?? 0
        bySigner[signer, default: FIFO()].append(entry)
        noteCount(of: signer, from: held, to: held + 1)
        while present.count > capacity {
            removeOldestOfLargestSigner()
        }
        return true
    }

    mutating func removeAll() {
        self = SeenPackets(capacity: capacity, lifetime: lifetime)
    }

    private mutating func removeExpired(at now: Duration) {
        while let oldest = order.first, oldest.expiry <= now {
            order.removeFirst()
            guard present[oldest.key]?.serial == oldest.serial else { continue }
            // The oldest present entry of all is the oldest of its signer's.
            removeOldest(of: oldest.signer)
        }
    }

    private mutating func removeOldestOfLargestSigner() {
        guard let signer = signersByCount[largestCount]?.first else { return }
        removeOldest(of: signer)
    }

    private mutating func removeOldest(of signer: Fingerprint) {
        guard let oldest = bySigner[signer]?.removeFirst() else { return }
        present[oldest.key] = nil
        let left = bySigner[signer]?.count ?? 0
        if left == 0 {
            bySigner[signer] = nil
        }
        noteCount(of: signer, from: left + 1, to: left)
    }

    private mutating func noteCount(of signer: Fingerprint, from old: Int, to new: Int) {
        if old > 0 {
            signersByCount[old]?.remove(signer)
            if signersByCount[old]?.isEmpty == true {
                signersByCount[old] = nil
            }
        }
        if new > 0 {
            signersByCount[new, default: []].insert(signer)
        }
        // A count moves by one at a time, so the largest moves by at most one.
        largestCount = max(largestCount, new)
        if largestCount > 0, signersByCount[largestCount] == nil {
            largestCount -= 1
        }
    }
}

/// A first-in, first-out queue that takes from the front without moving what's left each time.
private struct FIFO<Element: Sendable>: Sendable {
    private var elements: [Element] = []
    private var head = 0

    var count: Int {
        elements.count - head
    }

    var isEmpty: Bool {
        count == 0
    }

    var first: Element? {
        head < elements.count ? elements[head] : nil
    }

    mutating func append(_ element: Element) {
        elements.append(element)
    }

    @discardableResult
    mutating func removeFirst() -> Element? {
        guard head < elements.count else { return nil }
        let element = elements[head]
        head += 1
        if head == elements.count {
            elements.removeAll(keepingCapacity: true)
            head = 0
        } else if head > 1024, head * 2 > elements.count {
            elements.removeFirst(head)
            head = 0
        }
        return element
    }
}
