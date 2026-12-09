import SwiftUI

/// One reaction under an item, with how many people gave it and whether the person viewing is one of them.
///
/// The app tallies the reactions: with NamusKitMessaging, one summary for each different emoji among a message's
/// `Reaction`s, counting their authors, and including the person viewing when one of them is theirs. The kit shows
/// the tally, never who reacted.
///
/// ```swift
/// ReactionSummary(.emoji("👍"), count: 3, includesYou: true)
/// ReactionSummary(.symbol(systemImage: "heart.fill", title: Text("Like")), count: 12)
/// ```
public struct ReactionSummary: Sendable, Equatable, Identifiable {
    /// What a reaction shows.
    public enum Content: Sendable, Equatable {
        /// An emoji, drawn as it is; VoiceOver reads its name.
        case emoji(String)
        /// An SF Symbol, with the words VoiceOver reads for it.
        case symbol(systemImage: String, title: Text)
    }

    /// What the reaction shows.
    public var content: Content
    /// How many people gave it, as the app counted them.
    public var count: Int
    /// Whether the person viewing is one of them.
    public var includesYou: Bool

    /// The reaction's identifier among an item's reactions: its emoji, or its symbol's name. The kit's logs never
    /// write it.
    public var id: String {
        switch content {
        case .emoji(let emoji): emoji
        case .symbol(let systemImage, _): systemImage
        }
    }

    /// Creates a reaction's summary.
    ///
    /// - Parameters:
    ///   - content: What the reaction shows.
    ///   - count: How many people gave it.
    ///   - includesYou: Whether the person viewing is one of them; false by default.
    public init(_ content: Content, count: Int, includesYou: Bool = false) {
        self.content = content
        self.count = count
        self.includesYou = includesYou
    }

    /// The count the views show: never below one when the person viewing gave it, so their own reaction shows before
    /// the app's tally catches up, and never below zero.
    var shownCount: Int {
        max(count, includesYou ? 1 : 0)
    }
}
