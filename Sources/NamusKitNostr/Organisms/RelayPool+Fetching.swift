import Foundation

extension RelayPool {
    /// Reads one page of the stored events that match any of `filters`, on the chosen relays that are connected:
    /// newest first, from where the page `cursor` came with stopped.
    ///
    /// It asks each relay apart, at once, with the filters split to what that relay publishes it takes
    /// (``FilterPlan``), one request at a time, each until the relay sends the end of its stored events or
    /// ``Configuration/storedEventsTimeout`` passes. A relay that closes a request is left out of the page. Each event
    /// comes once across the pages of one fetch, whichever relays hold it and however many events share its second;
    /// every event is read but the rest of a second that holds more events than a cursor remembers, 380, or than a
    /// relay sends for one request, which is skipped and logged. Keep a page's ``FetchPage/next`` to read on, after a
    /// relaunch too, until it's `nil`.
    ///
    /// ```swift
    /// var cursor: FetchCursor?
    /// repeat {
    ///     let page = try await pool.fetch([Filter(kinds: [.textNote], authors: [friend])], after: cursor)
    ///     timeline.append(contentsOf: page.events)
    ///     cursor = page.next
    /// } while cursor != nil
    /// ```
    ///
    /// - Parameters:
    ///   - filters: Which events to read: those matching any of them, within their `since` and `until`. Their own
    ///     `limit` gives way to the page's.
    ///   - urls: The relays to read; every relay of the pool by default.
    ///   - pageSize: The most events a page holds, from 1 to 380, others taken to the nearer; 200 by default.
    ///   - cursor: Where the page starts: the ``FetchPage/next`` of the page before, or `nil` for the newest.
    /// - Throws: ``NostrError/invalidCursor`` for a cursor a fetch of other events gave, and
    ///   ``NostrError/noRelayAnswered`` when no chosen relay is connected, or each closes the request.
    public func fetch(
        _ filters: [Filter],
        on urls: Set<URL>? = nil,
        pageSize: Int = 200,
        after cursor: FetchCursor? = nil
    ) async throws(NostrError) -> FetchPage {
        var pager: FetchPager
        do throws(NostrError) {
            pager = try FetchPager(filters, pageSize: pageSize, after: cursor)
        } catch {
            log.warning("Refused a fetch's cursor: no fetch of these events gave it")
            throw error
        }
        let connected = connectedRelays()
        let sources = members.map(\.url).filter { (urls?.contains($0) ?? true) && connected.contains($0) }
        guard !sources.isEmpty else {
            log.warning("Didn't fetch: none of the relays to read is connected")
            throw .noRelayAnswered
        }
        while true {
            let byRelay = await answers(from: sources, to: pager.window)
            guard !byRelay.isEmpty else {
                log.warning("Didn't fetch: each of the \(sources.count) relay(s) closed the request")
                throw .noRelayAnswered
            }
            switch pager.read(Array(byRelay.joined())) {
            case .page(let page):
                log.info("""
                    Fetched \(page.events.count) event(s) from \(byRelay.count) relay(s)\
                    \(public: page.next == nil ? ", to the end" : ", with a cursor for more")
                    """)
                return page
            case .skippedSecond:
                log.warning("A second's events fill a whole request: skipped the rest of that second")
            }
        }
    }

    /// Asks each relay at `sources` for `window` at once, and returns the answers of each relay that answered every
    /// request: one list per relay.
    private func answers(from sources: [URL], to window: [Filter]) async -> [[FetchAnswer]] {
        await withTaskGroup(of: [FetchAnswer]?.self) { group in
            for url in sources {
                group.addTask { await self.answers(from: url, to: window) }
            }
            var answers: [[FetchAnswer]] = []
            for await answer in group {
                if let answer {
                    answers.append(answer)
                }
            }
            return answers
        }
    }

    /// Asks the relay at `url` for `window`, split to what it publishes it takes, one request at a time; `nil` when it
    /// closes a request, or is no longer connected once it has answered.
    private func answers(from url: URL, to window: [Filter]) async -> [FetchAnswer]? {
        var answers: [FetchAnswer] = []
        for request in FilterPlan(window, limits: publishedLimits(of: url).limits).requests {
            guard let events = await storedEvents(on: url, matching: request) else {
                log.debug("\(redacted: url.absoluteString) closed a fetch's request")
                return nil
            }
            answers.append(FetchAnswer(filters: request, events: events))
        }
        return connectedRelays().contains(url) ? answers : nil
    }

    /// The stored events the relay at `url` sends for `filters`, up to the end of them; `nil` when it closes the
    /// request instead.
    private func storedEvents(on url: URL, matching filters: [Filter]) async -> [Event]? {
        guard let subscription = try? await subscribe(to: filters, on: [url]) else { return nil }
        defer { unsubscribe(subscription) }
        var events: [Event] = []
        for await update in subscription {
            switch update {
            case .event(let event, _):
                events.append(event)
            case .endOfStoredEvents:
                return events
            case .closed:
                return nil
            }
        }
        return nil
    }
}
