import Foundation

/// What came of publishing an event under a plan: each relay's answer, and the plan's verdict on them.
public struct PublishResult: Sendable, Equatable {
    /// The ID of the event published.
    public let eventID: Event.ID

    /// The answer of each relay the event was sent to, by URL. A relay it wasn't sent to, because it would refuse it,
    /// isn't here.
    public let outcomes: [URL: PublishOutcome]

    /// What the answers mean under the plan: whether the event is published, and if it isn't, what to do next.
    public let verdict: PublishVerdict

    /// Creates a result, as a pool or a stand-in for one gives it.
    ///
    /// - Parameters:
    ///   - eventID: The ID of the event published.
    ///   - outcomes: The answer of each relay it was sent to.
    ///   - verdict: What they mean under the plan.
    public init(eventID: Event.ID, outcomes: [URL: PublishOutcome], verdict: PublishVerdict) {
        self.eventID = eventID
        self.outcomes = outcomes
        self.verdict = verdict
    }
}
