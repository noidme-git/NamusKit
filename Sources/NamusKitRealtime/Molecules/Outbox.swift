/// A message waiting to be written, and the caller waiting to hear how it fared.
struct Outgoing: Sendable, Identifiable {
    let id: UInt64
    let message: SocketMessage
    let continuation: CheckedContinuation<Result<Void, RealtimeError>, Never>
    /// How many times the message has been written and failed.
    var failedWrites = 0

    /// Tells the caller how the message fared. Called once for each message.
    func finish(_ result: Result<Void, RealtimeError>) {
        continuation.resume(returning: result)
    }
}

/// The messages waiting to be written, oldest first, at most its capacity of them.
///
/// One more message is refused, or makes room by dropping the oldest, as the overflow policy says. A message put back
/// after a failed write goes first, even past the capacity, as it was already taken.
struct Outbox<Item: Identifiable> {
    /// The most messages that wait; at least 1.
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

    /// Adds `item` behind the others, unless the outbox is full.
    ///
    /// - Returns: The messages turned away to keep the bound: `item` itself when it's refused, or the oldest ones
    ///   dropped to make room for it.
    mutating func add(_ item: Item) -> [Item] {
        guard items.count >= capacity else {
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
