import Foundation

extension Event {
    /// The whole second the event is dated, since 1970, as its JSON carries it.
    var timestamp: Int {
        unsignedEvent.timestamp
    }

    /// Whether `lhs` comes before `rhs` in the order relays keep and send stored events (NIP-01): it's newer, or of
    /// the same second with the lower ID, the first in the lexical order of its hex. Of two versions of a thing, the
    /// one that comes first is kept.
    static func comesFirst(_ lhs: Event, _ rhs: Event) -> Bool {
        lhs.timestamp != rhs.timestamp
            ? lhs.timestamp > rhs.timestamp
            : lhs.id.rawRepresentation.lexicographicallyPrecedes(rhs.id.rawRepresentation)
    }
}
