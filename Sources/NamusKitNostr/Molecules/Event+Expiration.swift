import Foundation

extension Event {
    /// When the event expires (NIP-40): the time its `expiration` tag gives, or nil when it has none.
    ///
    /// Only the first `expiration` tag counts. Its value is a time in whole seconds since 1970, written in decimal
    /// digits alone, as ``Tag/expiration(_:)`` writes it. A value that's anything else counts as none, so the event
    /// doesn't expire; a ``Relay`` logs such a value as it delivers the event.
    public var expirationDate: Date? {
        if case .date(let date) = expiration { date } else { nil }
    }

    /// Whether the event has expired at `date`: from its ``expirationDate`` on. An event without one never expires.
    ///
    /// NIP-40 asks clients to ignore an expired event, and lets relays delete it.
    public func isExpired(at date: Date) -> Bool {
        guard let expirationDate else { return false }
        return date >= expirationDate
    }

    /// What the event's first `expiration` tag says.
    var expiration: Expiration {
        guard let tag = tags.first(where: { $0.name == "expiration" }) else { return .absent }
        guard let seconds = tag.value.flatMap(DecimalDigits.decode) else { return .unreadable }
        return .date(Date(timeIntervalSince1970: TimeInterval(seconds)))
    }

    /// What an event's `expiration` tag says (NIP-40).
    enum Expiration: Equatable {
        /// The event has no expiration tag.
        case absent
        /// The event expires at this time.
        case date(Date)
        /// The tag's value isn't a time in whole seconds, so the event doesn't expire.
        case unreadable
    }
}
