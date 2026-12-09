import NamusKitSearch

/// Where an ``InboxModel`` finds messages by their words: NamusKitSearch's index, through ``IndexMessageSearch``, or a
/// stand-in in tests.
protocol MessageSearch: Sendable {
    /// The documents that match `query`, at most `limit` of them, in the query's order.
    ///
    /// - Throws: `SearchError.cancelled` when the task that asked is cancelled, and the index's error when it can't
    ///   be read.
    func results(for query: SearchQuery, limit: Int) async throws(SearchError) -> [SearchResult]
}
