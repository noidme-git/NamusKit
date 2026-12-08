/// A message waiting to be written, and the caller waiting to hear how it fared.
struct Outgoing: Sendable, Identifiable {
    let id: UInt64
    let message: SocketMessage
    let continuation: CheckedContinuation<Result<Void, RealtimeError>, Never>

    /// Tells the caller how the message fared. Called once for each message.
    func finish(_ result: Result<Void, RealtimeError>) {
        continuation.resume(returning: result)
    }
}

/// The messages waiting to be written, oldest first.
///
/// While the connection isn't open, the outbox holds at most its capacity: one more message is refused, or makes room
/// by dropping the oldest, as the overflow policy says. While it's open, every message is taken, as they're written
/// in turn.
struct Outbox<Item: Identifiable> {
    /// The most messages that wait while the connection isn't open; at least 1.
    let capacity: Int
    let overflowPolicy: WebSocketConnection.OverflowPolicy
    private var items: [Item] = []

    init(capacity: Int, overflowPolicy: WebSocketConnection.OverflowPolicy) {
        self.capacity = max(1, capacity)
        self.overflowPolicy = overflowPolicy
    }

    /// How many messages wait.
    var count: Int {
        items.count
    }

    var isEmpty: Bool {
        items.isEmpty
    }

    /// Adds `item` behind the others, unless the outbox is full while bounded.
    ///
    /// - Parameters:
    ///   - item: The message to add.
    ///   - isBounded: Whether the capacity applies: while the connection isn't open.
    /// - Returns: The messages turned away to keep the bound: `item` itself when it's refused, or the oldest ones
    ///   dropped to make room for it.
    mutating func add(_ item: Item, isBounded: Bool) -> [Item] {
        guard isBounded, items.count >= capacity else {
            items.append(item)
            return []
        }
        switch overflowPolicy {
        case .refuseNew:
            return [item]
        case .dropOldest:
            let dropped = Array(items.prefix(items.count - capacity + 1))
            items.removeFirst(dropped.count)
            items.append(item)
            return dropped
        }
    }

    /// Takes the oldest message out, to be written.
    mutating func takeFirst() -> Item? {
        items.isEmpty ? nil : items.removeFirst()
    }

    /// Puts a message whose write failed back at the front, to be written first on the next socket.
    mutating func putBack(_ item: Item) {
        items.insert(item, at: 0)
    }

    /// Takes out the message with `id`, if it still waits.
    mutating func remove(id: Item.ID) -> Item? {
        items.firstIndex { $0.id == id }.map { items.remove(at: $0) }
    }

    /// Takes out every waiting message.
    mutating func removeAll() -> [Item] {
        defer { items = [] }
        return items
    }
}
