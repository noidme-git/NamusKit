/// The choices an app makes about its inbox: which of the kit's filters its filter bar offers, how many conversations
/// can be pinned, whether blocked people's conversations show, and how search behaves.
///
/// ```swift
/// let inbox = InboxModel(
///     service: service,
///     directory: directory,
///     files: files,
///     policy: InboxPolicy(standardFilters: [.all, .unread], maximumPinnedCount: 5)
/// )
/// ```
///
/// Numbers below zero count as zero, whether they're given to the initialiser or set later.
public struct InboxPolicy: Sendable, Hashable {
    /// The kit's filters the filter bar offers, in order: some of ``InboxFilter/all``, ``InboxFilter/unread``,
    /// ``InboxFilter/contacts`` and ``InboxFilter/groups``, each once. Any other filter here is left out; the archive
    /// and the requests open from rows of their own.
    public var standardFilters: [InboxFilter] {
        didSet { standardFilters = Self.standard(standardFilters) }
    }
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
    ///   - standardFilters: The kit's filters the filter bar offers; all, unread, contacts and groups by default. An
    ///     app without contacts or groups leaves theirs out.
    ///   - maximumPinnedCount: The most conversations pinned at once; 3 by default.
    ///   - hidesBlockedPeople: Whether blocked people's conversations are kept out of sight; true by default.
    ///   - searchDelay: How long a search waits for the person to stop typing; a quarter of a second by default.
    ///   - maximumMessageResults: The most messages a search shows; 50 by default.
    public init(
        standardFilters: [InboxFilter] = [.all, .unread, .contacts, .groups],
        maximumPinnedCount: Int = 3,
        hidesBlockedPeople: Bool = true,
        searchDelay: Duration = .milliseconds(250),
        maximumMessageResults: Int = 50
    ) {
        self.standardFilters = Self.standard(standardFilters)
        self.maximumPinnedCount = max(maximumPinnedCount, 0)
        self.hidesBlockedPeople = hidesBlockedPeople
        self.searchDelay = max(searchDelay, .zero)
        self.maximumMessageResults = max(maximumMessageResults, 0)
    }

    /// The standard filters among `filters`, each once, in their order.
    private static func standard(_ filters: [InboxFilter]) -> [InboxFilter] {
        var kept: [InboxFilter] = []
        for filter in filters where filter.isStandard && !kept.contains(filter) {
            kept.append(filter)
        }
        return kept
    }
}
