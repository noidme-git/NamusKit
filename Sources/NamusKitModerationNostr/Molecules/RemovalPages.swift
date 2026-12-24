import Foundation
import NamusKitNostr

/// The operator's removals as an operator feed reads them, one request at a time: whether the relays sent a request's
/// stored events whole, or a relay closed the subscription first.
///
/// An end of stored events after a relay closed the subscription isn't a clean end: a relay pool sends it once every
/// relay has answered, and a relay that closed counts as one that answered. Pure value code: it doesn't log.
struct RemovalPages: Sendable {
    /// How a request's stored events ended.
    enum End: Sendable, Hashable {
        /// A relay closed the subscription before the end: what came stands, but the request wasn't answered whole.
        case cutShort
        /// The relays sent every stored event the request asked for.
        case caughtUp
    }

    /// The request whose stored events the relays are sending, from its asking until their end.
    private struct Round: Sendable {
        /// Whether a relay closed the subscription before the end.
        var wasClosed = false
    }

    private var round: Round?

    /// Whether the relays are sending the stored events of the request asked last: until their end.
    var isReadingStored: Bool {
        round != nil
    }

    /// Notes a new request, in place of the one before.
    mutating func asked() {
        round = Round()
    }

    /// Notes that a relay closed the subscription.
    mutating func closed() {
        round?.wasClosed = true
    }

    /// Notes the end of the request's stored events, and how it ended; nil when no request was waiting for one.
    mutating func ended() -> End? {
        guard let round else { return nil }
        self.round = nil
        return round.wasClosed ? .cutShort : .caughtUp
    }

    /// Forgets the request under way.
    mutating func reset() {
        round = nil
    }
}
