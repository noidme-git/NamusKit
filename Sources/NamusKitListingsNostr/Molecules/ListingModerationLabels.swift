import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitModeration

/// The operator's word on a listing, from the labels it put on the listing's address: NamusKitModeration's
/// `ContentLabel`s, such as an `OperatorFeed` gives for a listing's ``NamusKitListings/Listing/reportSubject``, as the
/// listing's ``NamusKitListings/ListingModeration``.
///
/// ```swift
/// let labels = ListingModerationLabels(operators: feed.issuers, namespace: "example.moderation")
/// listing.moderation = labels.moderation(of: listing.id, from: await feed.labels(for: listing.reportSubject))
/// ```
///
/// Public labels carry only the operator's coarse words, never a reason, so only those count:
///
/// - "removed" is a decision that removed the listing (`ModerationDecision.Outcome.removed`);
/// - "held", the listing held while the operator looks at it, and "warning", the listing shown behind a warning, are
///   decisions that restricted it (`ModerationDecision.Outcome.restricted`).
///
/// A removal outweighs the others, whichever came last, and the decision is dated by the newest label of the words of
/// its outcome. A label counts only when one of the ``operators`` put it on the listing's address in the ``namespace``:
/// one from anyone else, in another namespace, on another subject or of another word counts for nothing. A decision
/// from labels has no reasons, names no case, offers no appeal and points at no field: the operator tells the listing's
/// owner those privately.
///
/// Pure value code: it doesn't log.
public struct ListingModerationLabels: Sendable, Hashable {
    /// The operators whose labels count, as the labels name their issuer, such as an `OperatorFeed`'s `issuers`.
    public var operators: Set<PersonID>
    /// The namespace the operators label in, as the operator's configuration names it.
    public var namespace: String

    /// Creates the mapper of the labels `operators` put on listings in `namespace`.
    ///
    /// - Parameters:
    ///   - operators: The operators whose labels count, as the labels name their issuer.
    ///   - namespace: The operators' namespace, from the operator's configuration.
    public init(operators: Set<PersonID>, namespace: String) {
        self.operators = operators
        self.namespace = namespace
    }

    /// The moderation of the listing `listing` that `labels` hold: the outcome of the coarse words the operators put
    /// on its address in their namespace, a removal before the rest, dated by the newest label of its words; nil when
    /// they hold none.
    ///
    /// - Parameters:
    ///   - listing: The listing, by its identifier, which is the address its labels name.
    ///   - labels: Labels on the listing, and on anything else: only the operators' on its address count.
    public func moderation(of listing: Listing.ID, from labels: [ContentLabel]) -> ListingModeration? {
        let decided = labels.compactMap { label -> (outcome: ModerationDecision.Outcome, date: Date)? in
            guard operators.contains(label.issuer), label.namespace == namespace,
                  label.subjectID.rawValue == listing.rawValue,
                  let outcome = Self.outcomes[label.value] else { return nil }
            return (outcome, label.issuedDate)
        }
        let outcome: ModerationDecision.Outcome? = decided.contains { $0.outcome == .removed } ? .removed
            : decided.first?.outcome
        guard let outcome,
              let date = decided.lazy.filter({ $0.outcome == outcome }).map(\.date).max() else { return nil }
        return ListingModeration(decision: ModerationDecision(outcome: outcome, decisionDate: date))
    }

    /// The coarse words, and the outcome of each: the only words a public label carries that count.
    private static let outcomes: [String: ModerationDecision.Outcome] = [
        "removed": .removed,
        "held": .restricted,
        "warning": .restricted
    ]
}
