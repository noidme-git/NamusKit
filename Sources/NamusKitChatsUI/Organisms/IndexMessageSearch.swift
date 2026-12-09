import NamusKitSearch

/// Finds messages in a NamusKitSearch index, which writes what it does to its own log.
struct IndexMessageSearch: MessageSearch {
    /// The index a ``MessageIndexer`` keeps.
    let index: SearchIndex

    func results(for query: SearchQuery, limit: Int) async throws(SearchError) -> [SearchResult] {
        try await index.results(for: query, limit: limit)
    }
}
