import NamusKitIdentity

/// The packets taken lately, by key, so a copy that comes again, by another path or after a relay, is dropped.
///
/// It keeps a key for a lifetime, long enough that a copy coming later is dropped anyway as stale. Only packets that
/// passed their checks go in, so packets nobody can check can't push real ones out. It holds at most `capacity` keys,
/// and no more than twice that many notes of when they expire, so a flood can't grow it.
///
/// When it's full, the room is shared by the link each key came over, which a device can't make more of as it can
/// identities: the key that goes is from the link holding the most, and within that link it's the oldest key of the
/// identity that signed the most there. Among links or identities holding as many, the one that came to hold that many
/// first gives way. This device's own packets came over no link and count against none. So a device in range flooding
/// signed packets, under one identity or ever new ones, pushes out only keys that came over its own links, and can't
/// make a packet it captured from someone else new again.
///
/// What it can't stop: a flood relayed over the same link as another's packet, by the device at its other end or
/// from beyond it, can push that packet's key out, under ever new identities, so the packet is taken again when it's
/// replayed within its lifetime.
///
/// Times are on a monotonic clock: `now` never goes back from one call to the next.
struct SeenPackets: Sendable {
    /// What's noted with each key: where it came from, who signed it, and when it expires.
    private struct Entry: Sendable {
        var link: Mesh.LinkID?
        var signer: Fingerprint
        var expiry: Duration
        /// Tells this insertion from an earlier one of the same key, already gone.
        var serial: UInt64
    }

    /// One insertion, as the expiry queue notes it.
    private struct Insertion: Sendable {
        var key: Packet.Key
        var expiry: Duration
        var serial: UInt64
    }

    /// The keys that came over one link, by the identity that signed them.
    private struct LinkKeys: Sendable {
        /// Each signer's keys, oldest first.
        var bySigner: [Fingerprint: FIFO<Packet.Key>] = [:]
        var signers = Tally<Fingerprint>()
    }

    private var present: [Packet.Key: Entry] = [:]
    /// Every insertion, oldest first, so expired keys leave in order; an insertion whose key is gone is skipped, and
    /// cleared out once they outnumber the keys present.
    private var insertions = FIFO<Insertion>()
    /// The keys present, by the link they came over; nil is this device's own.
    private var byLink: [Mesh.LinkID?: LinkKeys] = [:]
    private var links = Tally<Mesh.LinkID?>()
    private var nextSerial: UInt64 = 0
    let capacity: Int
    let lifetime: Duration

    init(capacity: Int, lifetime: Duration) {
        self.capacity = max(1, capacity)
        self.lifetime = lifetime
    }

    /// How many keys it holds.
    var count: Int {
        present.count
    }

    /// How many insertions the expiry queue notes, those of keys gone included; never more than twice the capacity.
    var queuedInsertionCount: Int {
        insertions.count
    }

    func contains(_ key: Packet.Key, at now: Duration) -> Bool {
        guard let entry = present[key] else { return false }
        return entry.expiry > now
    }

    /// Notes `key`, of a packet `signer` signed that came over `link`, or this device's own when `link` is nil;
    /// returns false when it was seen already.
    @discardableResult
    mutating func insert(
        _ key: Packet.Key,
        signedBy signer: Fingerprint,
        over link: Mesh.LinkID?,
        at now: Duration
    ) -> Bool {
        removeExpired(at: now)
        guard present[key] == nil else { return false }
        let entry = Entry(link: link, signer: signer, expiry: now + lifetime, serial: nextSerial)
        nextSerial += 1
        present[key] = entry
        insertions.append(Insertion(key: key, expiry: entry.expiry, serial: entry.serial))
        byLink[link, default: LinkKeys()].bySigner[signer, default: FIFO()].append(key)
        byLink[link]?.signers.increment(signer)
        links.increment(link)
        while present.count > capacity, let fullest = links.largest {
            removeOldestKey(over: fullest)
        }
        compactInsertions()
        return true
    }

    mutating func removeAll() {
        self = SeenPackets(capacity: capacity, lifetime: lifetime)
    }

    private mutating func removeExpired(at now: Duration) {
        while let oldest = insertions.first, oldest.expiry <= now {
            insertions.removeFirst()
            guard let entry = present[oldest.key], entry.serial == oldest.serial else { continue }
            // Keys leave in the order they came, so the oldest present of all is the oldest of its signer's.
            removeOldestKey(over: entry.link, signedBy: entry.signer)
        }
    }

    /// Removes the oldest key, over `link`, of the identity that signed the most there.
    private mutating func removeOldestKey(over link: Mesh.LinkID?) {
        guard let signer = byLink[link]?.signers.largest else { return }
        removeOldestKey(over: link, signedBy: signer)
    }

    private mutating func removeOldestKey(over link: Mesh.LinkID?, signedBy signer: Fingerprint) {
        guard let key = byLink[link]?.bySigner[signer]?.removeFirst() else { return }
        present[key] = nil
        if byLink[link]?.bySigner[signer]?.isEmpty == true {
            byLink[link]?.bySigner[signer] = nil
        }
        byLink[link]?.signers.decrement(signer)
        links.decrement(link)
        if byLink[link]?.bySigner.isEmpty == true {
            byLink[link] = nil
        }
    }

    /// Clears out the insertions of keys gone once they outnumber the capacity, so the queue stays within twice it.
    private mutating func compactInsertions() {
        guard insertions.count > 2 * capacity else { return }
        let present = present
        insertions.removeAll { present[$0.key]?.serial != $0.serial }
    }
}

/// How many items each member holds, as counts go up or down by one, and which member to take from first: of those
/// holding the most, the one that has held that many the longest.
private struct Tally<Member: Hashable & Sendable>: Sendable {
    /// A member's count, and the members next to it in the line of those holding as many.
    private struct Place: Sendable {
        var count: Int
        var previous: Member?
        var next: Member?
    }

    /// The members holding one count, in the order they came to it.
    private struct Line: Sendable {
        var first: Member
        var last: Member
    }

    private var places: [Member: Place] = [:]
    private var lines: [Int: Line] = [:]
    private var largestCount = 0

    /// Of the members holding the most, the one that has held that many the longest; nil when none holds any.
    var largest: Member? {
        lines[largestCount]?.first
    }

    mutating func increment(_ member: Member) {
        let count = places[member]?.count ?? 0
        if count > 0 {
            leaveLine(member)
        }
        joinLine(member, count: count + 1)
        largestCount = max(largestCount, count + 1)
    }

    mutating func decrement(_ member: Member) {
        guard let count = places[member]?.count else { return }
        leaveLine(member)
        if count > 1 {
            joinLine(member, count: count - 1)
        } else {
            places[member] = nil
        }
        // A count moves by one at a time, so the largest moves by at most one.
        if largestCount > 0, lines[largestCount] == nil {
            largestCount -= 1
        }
    }

    private mutating func joinLine(_ member: Member, count: Int) {
        guard let line = lines[count] else {
            places[member] = Place(count: count)
            lines[count] = Line(first: member, last: member)
            return
        }
        places[line.last]?.next = member
        places[member] = Place(count: count, previous: line.last)
        lines[count]?.last = member
    }

    private mutating func leaveLine(_ member: Member) {
        guard let place = places[member] else { return }
        switch (place.previous, place.next) {
        case (nil, nil):
            lines[place.count] = nil
        case (let previous?, nil):
            places[previous]?.next = nil
            lines[place.count]?.last = previous
        case (nil, let next?):
            places[next]?.previous = nil
            lines[place.count]?.first = next
        case (let previous?, let next?):
            places[previous]?.next = next
            places[next]?.previous = previous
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

    /// Removes the elements `shouldBeRemoved` picks, keeping the order of the rest.
    mutating func removeAll(where shouldBeRemoved: (Element) -> Bool) {
        elements = elements[head...].filter { !shouldBeRemoved($0) }
        head = 0
    }
}
