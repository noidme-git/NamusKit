import Foundation
import NamusKitMessaging
import NamusKitUI

extension ReactionSummary {
    /// The tally under a message: one summary for each different emoji among its reactions, with how many people gave
    /// it and whether the person viewing is one of them.
    ///
    /// The most given come first. Of two given as often, the one given first comes first, so a tally doesn't reorder
    /// itself when a later reaction ties it; reactions given at the same moment go by their emoji, so the order never
    /// depends on how the reactions were stored.
    ///
    /// ```swift
    /// let tally = ReactionSummary.summaries(of: message.reactions, isYours: people.isYours)
    /// ```
    ///
    /// - Parameters:
    ///   - reactions: A message's reactions: NamusKitMessaging keeps at most one from each person.
    ///   - isYours: Whether the person viewing gave a reaction.
    /// - Returns: The summaries, most given first; none for no reaction.
    public static func summaries(
        of reactions: [Reaction],
        isYours: (Reaction) -> Bool
    ) -> [ReactionSummary] {
        struct Tally {
            var count = 0
            var first = Date.distantFuture
            var includesYou = false
        }
        var tallies: [String: Tally] = [:]
        for reaction in reactions {
            var tally = tallies[reaction.emoji, default: Tally()]
            tally.count += 1
            tally.first = min(tally.first, reaction.date)
            tally.includesYou = tally.includesYou || isYours(reaction)
            tallies[reaction.emoji] = tally
        }
        return tallies
            .sorted { lhs, rhs in
                if lhs.value.count != rhs.value.count { return lhs.value.count > rhs.value.count }
                if lhs.value.first != rhs.value.first { return lhs.value.first < rhs.value.first }
                return lhs.key < rhs.key
            }
            .map { ReactionSummary(.emoji($0.key), count: $0.value.count, includesYou: $0.value.includesYou) }
    }
}
