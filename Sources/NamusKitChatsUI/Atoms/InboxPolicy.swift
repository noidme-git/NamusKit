/// The choices an app makes about its inbox: how many conversations can be pinned, whether blocked people's
/// conversations show, and how search behaves.
///
/// ```swift
/// let inbox = InboxModel(store: store, files: files, policy: InboxPolicy(maximumPinnedCount: 5))
/// ```
///
/// Numbers below zero count as zero, whether they're given to the initialiser or set later.
public struct InboxPolicy: Sendable, Hashable {
    /// The most conversations pinned at once. Only the pins the main list shows count, so a pin on a conversation the
    /// person can't see never stops them pinning another; a list that shows more, as once someone is unblocked,
    /// keeps the latest pinned.
    public var maximumPinnedCount: Int {
        didSet { maximumPinnedCount = max(maximumPinnedCount, 0) }
    }
    /// Whether the conversations of people the person blocked are kept out of every list and search.
    public var hidesBlockedPeople: Bool
    /// How long the search waits after the person stops typing before it searches the messages. Conversations'
    /// names are matched at once.
    public var searchDelay: Duration {
        didSet { searchDelay = max(searchDelay, .zero) }
    }
    /// The most messages a search shows, newest first.
    public var maximumMessageResults: Int {
        didSet { maximumMessageResults = max(maximumMessageResults, 0) }
    }

    /// Creates a policy.
    ///
    /// - Parameters:
    ///   - maximumPinnedCount: The most conversations pinned at once; 3 by default.
    ///   - hidesBlockedPeople: Whether blocked people's conversations are kept out of sight; true by default.
    ///   - searchDelay: How long a search waits for the person to stop typing; a quarter of a second by default.
    ///   - maximumMessageResults: The most messages a search shows; 50 by default.
    public init(
        maximumPinnedCount: Int = 3,
        hidesBlockedPeople: Bool = true,
        searchDelay: Duration = .milliseconds(250),
        maximumMessageResults: Int = 50
    ) {
        self.maximumPinnedCount = max(maximumPinnedCount, 0)
        self.hidesBlockedPeople = hidesBlockedPeople
        self.searchDelay = max(searchDelay, .zero)
        self.maximumMessageResults = max(maximumMessageResults, 0)
    }
}
