import Foundation

extension RelayPool {
    /// Reads one page of the stored events that match any of `filters`, on the chosen relays that are connected:
    /// newest first, from where the page `cursor` came with stopped.
    ///
    /// It asks each relay apart, at once, with the filters split to what that relay publishes it takes
    /// (``FilterPlan``), one request at a time, each until the relay sends the end of its stored events or
    /// ``Configuration/storedEventsTimeout`` passes. Each event comes once across the pages of one fetch, whichever
    /// relays hold it and however many events share its second; every event is read but the rest of a second that
    /// holds more events than a cursor remembers, 380, or than a relay sends for one request, which is skipped and
    /// logged. Keep a page's ``FetchPage/next`` to read on, after a relaunch too, until it's `nil`.
    ///
    /// A page holds the events of the relays that answered. A relay that closes a request, or is no longer connected
    /// once it has answered, is left out of the page and logged; one whose end of stored events doesn't come before
    /// the timeout is taken as having sent all it holds. So a page can lack events only such a relay holds, and its
    /// cursor can move past them. A cancelled fetch gives no page at all.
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
    /// - Throws: ``NostrError/invalidCursor`` for a cursor a fetch of other events gave,
    ///   ``NostrError/noRelayAnswered`` when no chosen relay is connected, or each closes the request or goes away,
    ///   and ``NostrError/cancelled`` when the task is cancelled; `cursor` still holds the place after either of the
    ///   last two.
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
            guard !Task.isCancelled else {
                log.debug("Stopped a fetch: its task was cancelled")
                throw .cancelled
            }
            guard !byRelay.isEmpty else {
                log.warning("Didn't fetch: each of the \(sources.count) relay(s) closed the request or went away")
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

    /// Asks the relay at `url` for `window`, split to what it publishes it takes, one request at a time; `nil`, which
    /// leaves it out of the page, when it closes a request, is no longer connected once it has answered, or the
    /// fetch's task is cancelled.
    private func answers(from url: URL, to window: [Filter]) async -> [FetchAnswer]? {
        let requests = FilterPlan(window, limits: publishedLimits(of: url).limits).requests
        var answers: [FetchAnswer] = []
        for request in requests {
            guard let events = await storedEvents(on: url, matching: request) else { break }
            answers.append(FetchAnswer(filters: request, events: events))
        }
        guard answers.count == requests.count, connectedRelays().contains(url) else {
            if !Task.isCancelled {
                log.warning("""
                    Left \(redacted: url.absoluteString) out of a fetch's page: it closed a request or went away
                    """)
            }
            return nil
        }
        return answers
    }

    /// The stored events the relay at `url` sends for `filters`, up to the end of them; `nil` when it closes the
    /// request instead, or its subscription ends first, as it does when the fetch's task is cancelled.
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
