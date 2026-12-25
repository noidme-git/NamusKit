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
    /// cursor can move past them. A cancelled fetch gives no page at all. A filter with a ``Filter/search`` is read
    /// only from the relays that list NIP-50 in their information, and the others are asked for the rest of the
    /// filters.
    ///
    /// It pages by every event the relays send, and only then leaves out those that have expired (NIP-40), unless
    /// a relay that sent one has ``Relay/Configuration/dropsExpiredEvents`` off: a relay may still send an event it
    /// hasn't deleted yet. So a page can hold fewer events than its size, or none, and still have a cursor.
    ///
    /// A fetch with any filter that searches reads one page, with no cursor: a relay ranks its matches, best first, and
    /// sends its best by the page's size, so they can't be read on by date. The page holds the best of each relay's
    /// answer, then the second best of each, and so on, and the fetch's other filters are read only to that page too,
    /// so fetch a search apart from filters that don't search. To read further, use what the relay offers for it, such
    /// as words of its own in the search.
    ///
    /// ```swift
    /// var cursor: FetchCursor?
    /// repeat {
    ///     let page = try await pool.fetch([Filter(authors: [friend], kinds: [.textNote])], after: cursor)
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
    /// - Throws: ``NostrError/invalidCursor`` for a cursor a fetch of other events gave, or given with a search,
    ///   ``NostrError/noRelayAnswered`` when no chosen relay that reads any of the filters is connected, or each closes
    ///   the request or goes away, and ``NostrError/cancelled`` when the task is cancelled; `cursor` still holds the
    ///   place after either of the last two.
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
        if filters.contains(where: { $0.search != nil }) {
            await settleInformation(among: urls)
        }
        guard !Task.isCancelled else {
            log.debug("Stopped a fetch: its task was cancelled")
            throw .cancelled
        }
        let connected = connectedRelays()
        let sources = readers(of: filters, among: urls).filter { connected.contains($0.relay.url) }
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
            switch pager.read(Array(byRelay.joined()), at: now()) {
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

    /// Asks each chosen relay how many of its stored events match any of `filters` (NIP-45), all at once.
    ///
    /// Only a relay that lists NIP-45 in its information is asked, and for a filter with a ``Filter/search``, only
    /// one that lists NIP-50 too: one that doesn't search would count every event the rest of the filter matches. The
    /// pool waits for each relay's information it hasn't read yet, at most ``Configuration/storedEventsTimeout``, and
    /// takes a relay whose information hasn't come by then as one that lists neither. Relays count on their own, so
    /// the counts aren't added up: the same events held by two relays are in each one's count.
    ///
    /// ```swift
    /// let counts = await pool.count([Filter(authors: [friend], kinds: [.textNote])])
    /// let largest = counts.values.compactMap { try? $0.get() }.max { $0.count < $1.count }
    /// ```
    ///
    /// - Parameters:
    ///   - filters: Which events to count: those matching any of them, within their `since` and `until`.
    ///   - urls: The relays to ask; every relay of the pool by default. URLs the pool has no relay for are left out.
    /// - Returns: For each relay chosen, its count, or why there's none: ``NostrError/unsupportedByRelay(nip:)`` for
    ///   a relay that doesn't list a NIP the count needs, or closed the request or sent a notice while it waited;
    ///   ``NostrError/noRelayAnswered`` for one not connected, or that didn't answer within
    ///   ``Configuration/storedEventsTimeout``; and ``NostrError/cancelled`` once the task is cancelled.
    public func count(_ filters: [Filter], on urls: Set<URL>? = nil) async -> [URL: Result<CountResult, NostrError>] {
        let chosen = members.filter { urls?.contains($0.url) ?? true }
        await settleInformation(among: urls)
        let needed: Set<Int> = filters.contains { $0.search != nil } ? [45, 50] : [45]
        let missing: [URL: Int] = chosen.reduce(into: [:]) { missing, relay in
            missing[relay.url] = needed.subtracting(knownInformation[relay.url]?.supportedNIPs ?? []).min()
        }
        if !missing.isEmpty {
            log.notice("Left \(missing.count) of \(chosen.count) relay(s) out of a count: they don't list its NIPs")
        }
        let timeout = configuration.storedEventsTimeout
        let results = await withTaskGroup(of: (URL, Result<CountResult, NostrError>).self) { group in
            for relay in chosen {
                group.addTask {
                    if Task.isCancelled {
                        return (relay.url, .failure(.cancelled))
                    }
                    if let nip = missing[relay.url] {
                        return (relay.url, .failure(.unsupportedByRelay(nip: nip)))
                    }
                    return (relay.url, await relay.count(filters, timeout: timeout))
                }
            }
            var results: [URL: Result<CountResult, NostrError>] = [:]
            for await (url, result) in group {
                results[url] = result
            }
            return results
        }
        let counted = results.values.count(where: { (try? $0.get()) != nil })
        log.info("Counted on \(counted) of \(chosen.count) relay(s)")
        return results
    }

    /// The pool's relays among `urls`, or all of them for `nil`, that read any of `filters`, each with whether it reads
    /// those with a ``Filter/search`` too: only a relay that lists NIP-50 does, as the pool knows its information,
    /// which the caller settles first; one that doesn't would send every event the rest of such a filter matches, so
    /// it's asked for the others alone, and left out when there are none.
    func readers(of filters: [Filter], among urls: Set<URL>?) -> [(relay: Relay, searches: Bool)] {
        let chosen = members.filter { urls?.contains($0.url) ?? true }
        let readers = chosen.map { relay in
            (relay: relay, searches: knownInformation[relay.url]?.supportedNIPs.contains(50) == true)
        }
        let left = readers.count(where: { !$0.searches })
        if filters.contains(where: { $0.search != nil }), left > 0 {
            log.notice("Left \(left) of \(chosen.count) relay(s) out of a search: they don't list NIP-50")
        }
        return readers.filter { Self.filters(filters, readBy: $0.searches) != nil }
    }

    /// The filters of `filters` a relay reads: each of them when it `searches`, and otherwise those without a
    /// ``Filter/search``; `nil` when that leaves none of them, so the relay isn't asked.
    static func filters(_ filters: [Filter], readBy searches: Bool) -> [Filter]? {
        let read = searches ? filters : filters.filter { $0.search == nil }
        return read.isEmpty && !filters.isEmpty ? nil : read
    }

    /// Asks each relay at `sources` for what it reads of `window` at once, and returns the answers of each relay that
    /// answered every request: one list per relay, in the order of `sources`.
    private func answers(from sources: [(relay: Relay, searches: Bool)], to window: [Filter]) async -> [[FetchAnswer]] {
        await withTaskGroup(of: (Int, [FetchAnswer]?).self) { group in
            for (place, source) in sources.enumerated() {
                let read = Self.filters(window, readBy: source.searches) ?? []
                group.addTask { (place, await self.answers(from: source.relay.url, to: read)) }
            }
            var answers: [Int: [FetchAnswer]] = [:]
            for await (place, answer) in group {
                answers[place] = answer
            }
            return answers.sorted { $0.key < $1.key }.map(\.value)
        }
    }

    /// Asks the relay at `url` for `window`, split to what it publishes it takes, one request at a time; `nil`, which
    /// leaves it out of the page, when it closes a request, is no longer connected once it has answered, or the
    /// fetch's task is cancelled.
    private func answers(from url: URL, to window: [Filter]) async -> [FetchAnswer]? {
        let requests = FilterPlan(window, limits: publishedLimits(of: url).limits).requests
        let dropsExpiredEvents = relay(for: url)?.configuration.dropsExpiredEvents ?? true
        var answers: [FetchAnswer] = []
        for request in requests {
            guard let events = await storedEvents(on: url, matching: request) else { break }
            answers.append(FetchAnswer(filters: request, events: events, dropsExpiredEvents: dropsExpiredEvents))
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

    /// The stored events the relay at `url` sends for `filters`, up to the end of them, the expired ones too; `nil`
    /// when it closes the request instead, or its subscription ends first, as it does when the fetch's task is
    /// cancelled.
    private func storedEvents(on url: URL, matching filters: [Filter]) async -> [Event]? {
        guard let subscription = try? await subscribe(
            to: filters,
            on: [url],
            id: nil,
            resume: nil,
            dropsExpiredEvents: false,
            storedEventsTimeout: configuration.storedEventsTimeout
        ) else { return nil }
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
