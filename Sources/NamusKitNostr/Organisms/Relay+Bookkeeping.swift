import Foundation

/// A relay's open subscription.
struct SubscriptionChannel {
    /// The token of the subscribe call that opened it, so a stale ending can't close a newer one with the same ID.
    let token: UInt64
    let filters: [Filter]
    /// Whether an event that has expired as it comes is dropped: as the relay's configuration says, unless the
    /// subscription reads a fetch's answer, which is judged by every event the relay sent.
    let dropsExpiredEvents: Bool
    let continuation: AsyncStream<SubscriptionUpdate>.Continuation
    var seen: RecentEventIDs
    var hasReachedEnd = false
    /// How many updates the full queue has dropped since the reader last kept up.
    var droppedUpdates = 0
    /// The relay's refusal for want of credentials, while the subscription waits to be sent again once a key is
    /// accepted.
    var heldRefusal: HeldRefusal?
    /// How far the relay's answer has got, for a subscription that reads on with a cursor.
    var reading: CursorReading?
}

/// An event waiting for a relay's answer, and every publish waiting for it.
struct PendingPublication {
    let event: Event
    var waiters: [UInt64: PublicationWaiter] = [:]
    /// The relay's refusal for want of credentials, while the event waits to be sent again once a key is accepted.
    var heldRefusal: HeldRefusal?
}

/// One call to ``Relay/publish(_:priority:)`` waiting for its outcome.
struct PublicationWaiter {
    let continuation: CheckedContinuation<PublishOutcome, Never>
    /// The wait for the write, then the write and its timer, cancelled once the outcome is known.
    let writing: Task<Void, Never>

    func finish(with outcome: PublishOutcome) {
        writing.cancel()
        continuation.resume(returning: outcome)
    }
}

/// A count waiting for a relay's answer (NIP-45).
struct PendingCount {
    let continuation: CheckedContinuation<Result<CountResult, NostrError>, Never>
    /// The timer that ends the wait, cancelled once the answer comes.
    let timer: Task<Void, Never>
    /// The socket the count went out on, whose notice ends it.
    let socket: UInt64
}

/// The messages from a relay that failed their checks on one socket: the first was logged as a warning, and the rest
/// are counted for a report.
struct RejectedMessages {
    /// The socket they came on.
    var socket: UInt64 = 0
    /// How many failed their checks on the socket.
    var count = 0
    /// How many after the first aren't in a report yet.
    var unreported = 0
}
