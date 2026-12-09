/// Remembers the identifiers of the items received most recently, so that a copy arriving again is recognised and
/// dropped: one that came by a second transport, or was sent again because a receipt went missing.
///
/// It keeps at most ``capacity`` identifiers. Once it's full, each new one pushes out the oldest, so memory stays
/// bounded however long the app runs; make it large enough to cover the time copies can arrive in. A value type, it
/// lives wherever the code that receives items keeps its state, and it's `Codable` when its identifiers are, so the
/// app can save it and recognise copies that arrive after a relaunch.
///
/// ```swift
/// var received = DuplicateFilter<String>(capacity: 5_000)
///
/// func receive(_ message: Message) {
///     guard received.insert(message.id) else { return } // A copy: handled already.
///     show(message)
/// }
/// ```
///
/// Identifiers are compared whole, so when only an identifier and its sender together are unique, filter on a value
/// that holds both.
public struct DuplicateFilter<ID: Hashable & Sendable>: Sendable {
    private var recent: RecentKeys<ID>

    /// Creates an empty filter that remembers at most `capacity` identifiers.
    ///
    /// - Precondition: `capacity` is at least 1.
    public init(capacity: Int) {
        recent = RecentKeys(capacity: capacity)
    }

    /// The most identifiers the filter remembers.
    public var capacity: Int {
        recent.capacity
    }

    /// How many identifiers the filter remembers now.
    public var count: Int {
        recent.count
    }

    /// Whether an item with `id` was received recently: a new item with it would be a copy.
    public func contains(_ id: ID) -> Bool {
        recent.contains(id)
    }

    /// Notes that an item with `id` was received.
    ///
    /// - Returns: Whether this is the first time: false when an item with `id` was received recently, so this one is
    ///   a copy. A copy doesn't make the filter remember the identifier for longer.
    @discardableResult
    public mutating func insert(_ id: ID) -> Bool {
        recent.insert(id).inserted
    }

    /// Forgets every identifier.
    public mutating func removeAll() {
        recent.removeAll()
    }
}

extension DuplicateFilter: Equatable {
    /// Whether two filters have the same capacity and remember the same identifiers in the same order.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.capacity == rhs.capacity && lhs.recent.keys == rhs.recent.keys
    }
}

extension DuplicateFilter: Codable where ID: Codable {
    private enum CodingKeys: String, CodingKey {
        case capacity
        case ids
    }

    /// Decodes a filter saved with ``encode(to:)``.
    ///
    /// - Throws: `DecodingError.dataCorrupted` for a capacity below 1. Of more identifiers than the capacity, it keeps
    ///   the most recent.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let capacity = try container.decode(Int.self, forKey: .capacity)
        guard capacity >= 1 else {
            throw DecodingError.dataCorruptedError(
                forKey: .capacity,
                in: container,
                debugDescription: "A duplicate filter remembers at least one identifier."
            )
        }
        self.init(capacity: capacity)
        for id in try container.decode([ID].self, forKey: .ids) {
            insert(id)
        }
    }

    /// Encodes the filter's capacity and the identifiers it remembers, oldest first.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(capacity, forKey: .capacity)
        try container.encode(recent.keys, forKey: .ids)
    }
}
