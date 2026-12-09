/// The most recent distinct keys, up to a capacity: inserting a new key into a full set forgets the oldest, in
/// constant time.
struct RecentKeys<Key: Hashable & Sendable>: Sendable {
    /// The most keys kept.
    let capacity: Int
    private var members: Set<Key> = []
    /// The keys in the order they came, as a ring once it's full.
    private var ring: [Key] = []
    /// Where the oldest key is in ``ring``, once it's full.
    private var oldest = 0

    /// An empty set that keeps at most `capacity` keys.
    ///
    /// - Precondition: `capacity` is at least 1.
    init(capacity: Int) {
        precondition(capacity >= 1, "A set of recent keys keeps at least one key.")
        self.capacity = capacity
    }

    /// How many keys are kept.
    var count: Int {
        ring.count
    }

    /// The keys kept, oldest first.
    var keys: [Key] {
        Array(ring[oldest...] + ring[..<oldest])
    }

    /// Whether `key` is kept.
    func contains(_ key: Key) -> Bool {
        members.contains(key)
    }

    /// Keeps `key` unless it's kept already, forgetting the oldest key when the set is full.
    ///
    /// - Returns: Whether `key` was new, and the key forgotten to make room for it, if any. A key kept already keeps
    ///   its place: it's forgotten as soon as it would have been.
    @discardableResult
    mutating func insert(_ key: Key) -> (inserted: Bool, forgotten: Key?) {
        guard members.insert(key).inserted else { return (false, nil) }
        guard ring.count == capacity else {
            ring.append(key)
            return (true, nil)
        }
        let forgotten = ring[oldest]
        members.remove(forgotten)
        ring[oldest] = key
        oldest = (oldest + 1) % capacity
        return (true, forgotten)
    }

    /// Forgets every key.
    mutating func removeAll() {
        members = []
        ring = []
        oldest = 0
    }
}
