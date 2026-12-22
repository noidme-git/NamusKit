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
        /// An SF Symbol, with the words VoiceOver reads for it. The symbol's name identifies the reaction, so an item's
        /// reactions each use a different symbol: give one symbol one meaning, not "Like" and "Love" on the same heart.
        case symbol(systemImage: String, title: Text)
    }

    /// What the reaction shows.
    public var content: Content
    /// How many people gave it, as the app counted them.
    public var count: Int
    /// Whether the person viewing is one of them.
    public var includesYou: Bool

    /// The reaction's identifier among an item's reactions: its emoji, or its symbol's name, so no two of an item's
    /// reactions show the same one. Unlike other values' identifiers, it isn't the app's to choose, and the kit's logs
    /// never write it.
    public var id: String {
        content.id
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

extension ReactionSummary.Content {
    /// What tells this reaction from others, among an item's reactions and a picker's choices alike: its emoji, or its
    /// symbol's name.
    var id: String {
        switch self {
        case .emoji(let emoji): emoji
        case .symbol(let systemImage, _): systemImage
        }
    }
}
