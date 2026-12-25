import Foundation
import NamusKitNostr

/// What came of publishing an event to some relays, as ``ListingRelays`` gives it: each one's answer, and the relays
/// the pool deferred it at for their health, which may take it when it's sent again. A relay in neither was left out.
struct Publication: Sendable, Equatable {
    /// The answer of each relay the event was sent to, by URL.
    var outcomes: [URL: PublishOutcome] = [:]

    /// The relays the event wasn't sent to for now, because the pool rests them or has paused writes to them.
    var deferred: Set<URL> = []
}
