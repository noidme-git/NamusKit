import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces

extension NostrAreaPostService {
    // MARK: Reading

    /// The posts in `cover` that match `query`: the stored ones newest first, unless the query leaves them out, then
    /// the end of them, then new posts and withdrawals as the relays pass them on.
    ///
    /// It subscribes on the configured relays with the feed's filters for the cover and the query, and with a filter
    /// for the deletions (NIP-09) of the feed's kinds made from now on, so a withdrawal reaches the reader as it's
    /// made. An event is read back checked: one the filters don't match, the mapping or codec refuses, the cover
    /// doesn't hold, or that has expired, is skipped. The end of the stored posts is complete when a configured relay
    /// is connected and hasn't closed the read. The stream ends with ``AreaPost/Update/ended(_:)`` when the relays
    /// end the read, and the read ends when the consumer stops iterating.
    ///
    /// - Throws: ``AreaPostError/invalid(field:)`` naming `authors` for a person the app's `PersonKeys` knows no key
    ///   for, ``AreaPostError/unsupported`` when one value of each list is more than the relays take in a filter, and
    ///   ``AreaPostError/unavailable`` when the read can't start.
    public func updates(
        in cover: AreaCover,
        matching query: AreaPostQuery
    ) async throws(AreaPostError) -> AsyncStream<AreaPost<Body>.Update> {
        let filters = try mapping.filters(
            in: cover, matching: query, maximumValuesPerFilter: configuration.maximumValuesPerFilter,
            limit: query.includesStored ? nil : 0
        )
        let (stream, continuation) = AsyncStream.makeStream(of: AreaPost<Body>.Update.self)
        guard !filters.isEmpty else {
            log.debug("A read that asks for no one or no kind")
            continuation.yield(.endOfStoredPosts(isComplete: true))
            continuation.yield(.ended(nil))
            continuation.finish()
            return stream
        }
        let deletions = Filter(
            kinds: [.deletion], tags: ["k": Set(mapping.codec.kinds.map { String($0.rawValue) })], since: now()
        )
        let subscription: Subscription
        do throws(NostrError) {
            subscription = try await relays.subscribe(
                to: filters + [deletions], on: configuration.relays, id: nil, resume: nil
            )
        } catch {
            log.warning("A read didn't start: \(error)")
            throw .unavailable
        }
        log.info("Reading an area with \(filters.count) filter(s)")
        let reader = Reader(
            reading: ReadEvents(mapping: mapping, filters: filters, cover: cover, now: now),
            deletions: deletions,
            relays: relays,
            chosen: configuration.relays,
            log: log
        )
        let task = Task {
            await reader.read(subscription, into: continuation)
        }
        continuation.onTermination = { _ in task.cancel() }
        return stream
    }

    /// One page of the stored posts in `cover` that match `query`, newest first: the newest without a cursor, and the
    /// one older than a page with `cursor`, its ``AreaPost/Page/next``.
    ///
    /// It reads through the relays' paged fetch, whose cursor it wraps: opaque text of at most 4 KiB, which reads on
    /// only for the same cover and query. Posts are read back checked, as ``updates(in:matching:)`` reads them, so a
    /// page may hold fewer than the page size and still have a next one. It's complete when every configured relay
    /// is connected.
    ///
    /// - Throws: ``AreaPostError/malformed`` for a cursor another read gave, ``AreaPostError/unavailable`` when no
    ///   relay answered, and what ``updates(in:matching:)`` throws for the query.
    public func page(
        in cover: AreaCover,
        matching query: AreaPostQuery,
        after cursor: AreaPost<Body>.Page.Cursor?
    ) async throws(AreaPostError) -> AreaPost<Body>.Page {
        let filters = try mapping.filters(
            in: cover, matching: query, maximumValuesPerFilter: configuration.maximumValuesPerFilter
        )
        guard !filters.isEmpty else {
            log.debug("A page that asks for no one or no kind")
            return AreaPost<Body>.Page(posts: [], next: nil, isComplete: true)
        }
        var start: FetchCursor?
        if let cursor {
            do throws(NostrError) {
                start = try FetchCursor(cursor.rawValue)
            } catch {
                log.warning("A page's cursor isn't one a read of this area gave")
                throw .malformed
            }
        }
        let page = try await fetch(filters, after: start)
        let reading = ReadEvents(mapping: mapping, filters: filters, cover: cover, now: now)
        let posts = page.events.compactMap { reading.post(from: $0) }
        let connected = await relays.connectedRelays()
        let isComplete = configuration.relays.map { $0.isSubset(of: connected) } ?? !connected.isEmpty
        log.debug("Read a page of \(posts.count) of \(page.events.count) event(s)")
        return AreaPost<Body>.Page(
            posts: posts, next: page.next.flatMap { AreaPost<Body>.Page.Cursor(rawValue: $0.text) },
            isComplete: isComplete
        )
    }

    /// The posts with these IDs, and the newest version at each of these addresses, wherever they're filed: none
    /// expired, withdrawn or ephemeral, as relays serve none of them.
    ///
    /// - Throws: ``AreaPostError/unavailable`` when no relay answered.
    public func posts(_ targets: Set<AreaPost<Body>.Target>) async throws(AreaPostError) -> [AreaPost<Body>] {
        var ids: Set<Event.ID> = []
        var addresses: [Event.Address] = []
        for target in targets {
            switch target {
            case .post(let id):
                if let id = try? Event.ID(hexEncoded: id.rawValue) { ids.insert(id) }
            case .address(let address):
                if let address = Event.Address(tagValue: address.rawValue) { addresses.append(address) }
            }
        }
        var filters = ids.isEmpty ? [] : [Filter(ids: ids, kinds: mapping.codec.kinds)]
        filters += addresses.map { address in
            Filter(authors: [address.author], kinds: [address.kind], tags: ["d": [address.identifier]])
        }
        let events = filters.isEmpty ? [] : try await storedEvents(filters)
        let reading = ReadEvents(mapping: mapping, filters: filters, cover: .everywhere, now: now)
        var newest: [AreaPost<Body>.Address: AreaPost<Body>] = [:]
        var posts: [AreaPost<Body>] = []
        for post in events.compactMap({ reading.post(from: $0) }) {
            guard let address = post.address else {
                posts.append(post)
                continue
            }
            if let kept = newest[address], kept.creationDate >= post.creationDate {
                continue
            }
            newest[address] = post
        }
        posts += newest.values
        log.debug("Read \(posts.count) post(s) of \(targets.count) asked for")
        return posts.sorted { ($0.creationDate, $1.id.rawValue) > ($1.creationDate, $0.id.rawValue) }
    }

    /// Every stored event that matches `filters` on the configured relays, through every page.
    func storedEvents(_ filters: [Filter]) async throws(AreaPostError) -> [Event] {
        var events: [Event] = []
        var cursor: FetchCursor?
        repeat {
            let page = try await fetch(filters, after: cursor)
            events += page.events
            cursor = page.next
        } while cursor != nil
        return events
    }

    /// One page of the stored events that match `filters`, from `cursor`.
    private func fetch(_ filters: [Filter], after cursor: FetchCursor?) async throws(AreaPostError) -> FetchPage {
        do throws(NostrError) {
            return try await relays.fetch(
                filters, on: configuration.relays, pageSize: configuration.pageSize, after: cursor
            )
        } catch .invalidCursor {
            log.warning("A page's cursor isn't one a read of this area gave")
            throw .malformed
        } catch {
            log.warning("No relay gave a page: \(error)")
            throw .unavailable
        }
    }
}

/// How a read takes each event the relays send: as a post of the feed when the read's filters match it, the mapping
/// and the codec read it, the cover holds it and it hasn't expired.
struct ReadEvents<Codec: AreaEventCodec>: Sendable {
    let mapping: AreaEventMapping<Codec>
    let filters: [Filter]
    let cover: AreaCover
    let now: @Sendable () -> Date

    /// The post `event` is, or nil when the read skips it.
    func post(from event: Event) -> AreaPost<Codec.Body>? {
        guard filters.contains(where: { $0.matches(event) }),
              let post = mapping.post(from: event),
              cover.contains(post.scope),
              !post.isExpired(at: now()) else { return nil }
        return post
    }
}

/// One stream of an area's updates: it hands on what the read's subscription brings, checked, until the relays end it
/// or its consumer stops, then closes the subscription.
struct Reader<Codec: AreaEventCodec>: Sendable {
    let reading: ReadEvents<Codec>
    /// The filter of the deletions of the feed's kinds.
    let deletions: Filter
    let relays: any RelayService
    /// The relays the read is on; nil for every relay.
    let chosen: Set<URL>?
    let log: Log

    /// Hands on the updates of `subscription` to `continuation`, then ends it.
    func read(
        _ subscription: Subscription,
        into continuation: AsyncStream<AreaPost<Codec.Body>.Update>.Continuation
    ) async {
        var closed: Set<URL> = []
        var skipped = 0
        for await update in subscription {
            switch update {
            case .event(let event, _) where event.kind == .deletion:
                if let deletion = deletion(from: event) {
                    continuation.yield(.deletion(deletion))
                } else {
                    skipped += 1
                }
            case .event(let event, _):
                if let post = reading.post(from: event) {
                    continuation.yield(.post(post))
                } else {
                    skipped += 1
                }
            case .endOfStoredEvents:
                let connected = await relays.connectedRelays()
                let answering = (chosen.map { connected.intersection($0) } ?? connected).subtracting(closed)
                let isComplete = !answering.isEmpty
                log.debug("The stored posts end (complete: \(isComplete)); \(skipped) event(s) skipped")
                continuation.yield(.endOfStoredPosts(isComplete: isComplete))
            case .closed(let reason, let relay):
                closed.insert(relay)
                log.notice("A relay closed a read: \(public: reason)")
            }
        }
        await relays.unsubscribe(subscription)
        log.debug("A read ended; \(skipped) event(s) skipped")
        continuation.yield(.ended(nil))
        continuation.finish()
    }

    /// The withdrawal `event` is: by a person the app knows, of the posts it names; nil when it isn't one.
    func deletion(from event: Event) -> AreaPost<Codec.Body>.Deletion? {
        guard deletions.matches(event),
              let author = reading.mapping.people.person(for: event.author),
              let targets = event.deletionTargets else { return nil }
        let ids = targets.ids.map { AreaPost<Codec.Body>.ID($0) }
        let addresses = targets.addresses.compactMap { AreaPost<Codec.Body>.Address(rawValue: $0.tagValue) }
        let named = Set(ids.map { AreaPost<Codec.Body>.Target.post($0) } + addresses.map { .address($0) })
        guard !named.isEmpty else { return nil }
        return AreaPost<Codec.Body>.Deletion(author: author, targets: named, date: event.createdAt)
    }
}
