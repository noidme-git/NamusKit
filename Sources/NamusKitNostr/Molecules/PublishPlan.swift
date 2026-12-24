import Foundation
import NamusKitAPI

/// How to publish an event: which relays to send it to, which of them must accept it, how urgent it is, and which
/// answer means a relay holds it back. A ``RelayPool`` publishes under a plan and gives a ``PublishVerdict``.
///
/// ```swift
/// // An app whose own relay must hold every event, mirrored to the others when they take it.
/// let plan = PublishPlan(
///     acceptance: .these([ownRelay]),
///     priority: .high,
///     heldAnswer: RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")
/// )
/// let result = await pool.publish(event, plan: plan)
/// ```
public struct PublishPlan: Sendable, Equatable {
    /// Which relays must accept an event for it to count as published.
    public enum Acceptance: Sendable, Equatable {
        /// Any one of the relays it's sent to: the usual client's choice.
        case anyOne

        /// Every relay it's sent to, as for mirrors.
        case all

        /// Each of these relays, as for an app whose own relay must hold the event. It's sent to them whatever
        /// ``PublishPlan/relays`` says; the other relays it's sent to may take it or not.
        case these(Set<URL>)
    }

    /// The relays to send the event to, or `nil`, the default, for every relay of the pool.
    public var relays: Set<URL>?

    /// Which relays must accept the event: any one of them by default.
    public var acceptance: Acceptance

    /// How urgent the event is among an app's writes: `.high` for what a person just sent, `.normal`, the default,
    /// for most, `.low` for bulk and sends again.
    public var priority: WriteBudget.Priority

    /// The proof of work an app may do on the event when a relay asks for more (NIP-13), whose time limits bound
    /// that mining; `nil`, the default, when it does none.
    public var proofOfWork: ProofOfWork?

    /// The answer that means a relay holds the event back, as for review, such as `restricted: held for review`; `nil`,
    /// the default, when no answer means that, and such an answer is a refusal.
    public var heldAnswer: RelayReason.Pattern?

    /// Creates a plan.
    ///
    /// - Parameters:
    ///   - relays: The relays to send the event to; every relay of the pool by default.
    ///   - acceptance: Which of them must accept it; any one by default.
    ///   - priority: How urgent it is; `.normal` by default.
    ///   - proofOfWork: The proof of work an app may do when a relay asks for more; none by default.
    ///   - heldAnswer: The answer that means a relay holds it back; none by default.
    public init(
        relays: Set<URL>? = nil,
        acceptance: Acceptance = .anyOne,
        priority: WriteBudget.Priority = .normal,
        proofOfWork: ProofOfWork? = nil,
        heldAnswer: RelayReason.Pattern? = nil
    ) {
        self.relays = relays
        self.acceptance = acceptance
        self.priority = priority
        self.proofOfWork = proofOfWork
        self.heldAnswer = heldAnswer
    }
}
