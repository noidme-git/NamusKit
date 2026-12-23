import Foundation
import NamusKitChatUI
import NamusKitSearch

extension InboxModel {
    /// Searches again for what the person typed: names at once, messages after the policy's delay.
    func searchTextChanged(from oldValue: String) {
        guard searchText != oldValue else { return }
        searchTask?.cancel()
        searchTask = nil
        let query = SearchQuery(searchText)
        guard !query.isEmpty else {
            if !searchResults.isEmpty || isSearchingMessages {
                searchLog.debug("The search ended")
            }
            searchResults = InboxSearchResults()
            isSearchingMessages = false
            return
        }
        searchResults.conversations = SearchMatching.conversations(in: allRows, matching: query)
        searchLog.debug("\(searchResults.conversations.count) conversations' names match what was typed")
        guard let search, policy.maximumMessageResults > 0 else {
            searchResults.messages = []
            isSearchingMessages = false
            return
        }
        isSearchingMessages = true
        // Measured from now, so a task that starts late still searches when the person has stopped typing.
        let stopwatch = stopwatch
        let deadline = stopwatch.elapsed + policy.searchDelay
        searchTask = Task { [weak self] in
            do {
                try await stopwatch.sleep(until: deadline)
            } catch {
                return
            }
            await self?.searchMessages(for: query, in: search)
        }
    }

    /// Searches for messages in the conversations the inbox lists, but requests.
    private func searchMessages(for query: SearchQuery, in search: any MessageSearch) async {
        let conversations = Set(allRows.filter { !$0.isRequest }.map(\.id))
        let results: [MessageSearchResult]
        do {
            results = try await search.messages(
                matching: query,
                in: conversations,
                limit: policy.maximumMessageResults
            )
        } catch {
            guard !Self.isCancellation(error) else {
                searchLog.debug("A search for messages was cancelled")
                return
            }
            guard !Task.isCancelled else { return }
            searchLog.error("Couldn't search the messages: \(error)")
            searchResults.messages = []
            isSearchingMessages = false
            return
        }
        guard !Task.isCancelled else {
            searchLog.debug("A search for messages was overtaken by what was typed next")
            return
        }
        let current = Dictionary(allRows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let shown = Array(results.prefix(policy.maximumMessageResults))
        searchResults.messages = SearchMatching.messages(in: shown, rows: current)
        isSearchingMessages = false
        searchLog.info("Searched the messages: \(searchResults.messages.count) found")
    }

    /// Whether `error` says the search stopped because the task that asked was cancelled.
    nonisolated private static func isCancellation(_ error: any Error) -> Bool {
        error is CancellationError || (error as? SearchError) == .cancelled
    }

    /// Keeps the search results' rows as the rows are now, and matches names again.
    func refreshSearchResults() {
        let query = SearchQuery(searchText)
        guard !query.isEmpty else { return }
        let rowsByID = Dictionary(allRows.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let refreshed = InboxSearchResults(
            conversations: SearchMatching.conversations(in: allRows, matching: query),
            messages: SearchMatching.refreshed(searchResults.messages, rows: rowsByID)
        )
        if refreshed != searchResults {
            searchResults = refreshed
        }
    }
}
