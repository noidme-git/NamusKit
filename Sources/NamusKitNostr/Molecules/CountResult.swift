import NamusKitWire

/// How many stored events a relay says match a count's filters (NIP-45), and whether that number is an estimate.
///
/// ``RelayPool/count(_:on:)`` gives one for each relay that answered. Relays count on their own: the same events held
/// by two relays are counted by each, so counts from several relays are never added up.
public struct CountResult: Sendable, Hashable {
    /// The number of matching events the relay holds, zero or more.
    public let count: Int

    /// Whether the relay estimated ``count`` rather than counted each event, as a large relay may.
    public let isApproximate: Bool

    /// Creates a count.
    ///
    /// - Parameters:
    ///   - count: The number of matching events, taken as zero when it's less.
    ///   - isApproximate: Whether the number is an estimate; `false` by default.
    public init(count: Int, isApproximate: Bool = false) {
        self.count = max(0, count)
        self.isApproximate = isApproximate
    }
}

extension CountResult {
    /// The count as the object a relay's `COUNT` message carries: `approximate` only when it's an estimate.
    var json: JSONValue {
        var object: [String: JSONValue] = ["count": .number(Double(min(count, JSONValue.largestExactInteger)))]
        if isApproximate {
            object["approximate"] = .bool(true)
        }
        return .object(object)
    }

    /// Reads the object a relay's `COUNT` message carries: a whole `count`, zero or more, and `approximate` when the
    /// relay gives it, ignoring fields a count doesn't need.
    ///
    /// - Throws: ``NostrError/malformedMessage`` when the count is missing or isn't such a number, or `approximate`
    ///   isn't true or false.
    init(json: JSONValue) throws(NostrError) {
        guard case .object(let object) = json,
              case .number(let raw)? = object["count"],
              let count = Int(exactly: raw), count >= 0 else {
            throw .malformedMessage
        }
        switch object["approximate"] {
        case nil:
            self.init(count: count)
        case .bool(let isApproximate)?:
            self.init(count: count, isApproximate: isApproximate)
        default:
            throw .malformedMessage
        }
    }
}
