import SwiftUI

/// One choice in a poll, with its votes once the results show.
///
/// The app tallies the votes and decides when people may see them: a count is nil while the results are hidden,
/// such as until the person has voted. The kit shows each option's share of a total the app gives, so a poll where
/// people may choose several options can share by voters rather than votes.
///
/// ```swift
/// PollOption(id: "saturday", title: Text(verbatim: option.text), voteCount: 4, isChosen: true)
/// ```
public struct PollOption: Sendable, Equatable, Identifiable {
    /// The option's identifier, unique in its poll. The kit's logs write it only redacted.
    public var id: String
    /// The option's words.
    public var title: Text
    /// How many votes it has, or nil while the results are hidden.
    public var voteCount: Int?
    /// Whether the person viewing chose it.
    public var isChosen: Bool

    /// Creates a poll option.
    ///
    /// - Parameters:
    ///   - id: The option's identifier, unique in its poll.
    ///   - title: The option's words.
    ///   - voteCount: How many votes it has; nil, hidden, by default.
    ///   - isChosen: Whether the person viewing chose it; false by default.
    public init(id: String, title: Text, voteCount: Int? = nil, isChosen: Bool = false) {
        self.id = id
        self.title = title
        self.voteCount = voteCount
        self.isChosen = isChosen
    }

    /// The option's share of `total`, from 0 to 1, as its bar shows it: nil only while its count is hidden; none while
    /// there's no total, as in a poll no one has voted in yet; a count below zero as none, and never more than the
    /// whole.
    ///
    /// - Parameter total: What the share is of, as the app counts it: every vote, or every voter where people may
    ///   choose several options.
    func share(of total: Int) -> Double? {
        guard let voteCount else { return nil }
        guard total > 0 else { return 0 }
        return min(Double(max(voteCount, 0)) / Double(total), 1)
    }
}
