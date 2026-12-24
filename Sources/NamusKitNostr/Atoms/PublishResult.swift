import Foundation

/// What came of publishing an event under a plan: each relay's answer, the relays it was deferred at for their health,
/// and the plan's verdict on them.
public struct PublishResult: Sendable, Equatable {
    /// The ID of the event published.
    public let eventID: Event.ID

    /// The answer of each relay the event was sent to, by URL. A relay it wasn't sent to isn't here: one that would
    /// refuse it, and one in ``deferred``.
    public let outcomes: [URL: PublishOutcome]

    /// The relays the event wasn't sent to for now, by URL, each with how long until it takes writes again: those
    /// the pool's ``RelayHealth`` rests or has paused writes to. Each may take the event when it's sent again after
    /// that wait; the wait is the pool's, not one the relay asked for.
    public let deferred: [URL: Duration]

    /// What the answers mean under the plan: whether the event is published, and if it isn't, what to do next.
    public let verdict: PublishVerdict

    /// Creates a result, as a pool or a stand-in for one gives it.
    ///
    /// - Parameters:
    ///   - eventID: The ID of the event published.
    ///   - outcomes: The answer of each relay it was sent to.
    ///   - deferred: The relays it wasn't sent to for now, each with how long until it takes writes again; none by
    ///     default.
    ///   - verdict: What they mean under the plan.
    public init(
        eventID: Event.ID,
        outcomes: [URL: PublishOutcome],
        deferred: [URL: Duration] = [:],
        verdict: PublishVerdict
    ) {
        self.eventID = eventID
        self.outcomes = outcomes
        self.deferred = deferred
        self.verdict = verdict
    }
}
