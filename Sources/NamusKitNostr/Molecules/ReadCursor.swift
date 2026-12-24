import Foundation
import NamusKitCore
import Synchronization

/// Where a subscription has read each relay to, kept across launches, so that it reads on from there instead of from
/// the start: each relay is asked only for the events `since` that point.
///
/// Give one to ``RelayPool/subscribe(to:on:id:resume:)``, under a key of the app's own for what the subscription reads.
/// Events dated as they're sent read on with the defaults. Gift wraps are dated up to ``GiftWrapping/dateSpread`` back,
/// so an inbox of them overlaps that much, with no longest look-back, which would cut the overlap and skip what came
/// while the app was closed:
///
/// ```swift
/// let wrapping = GiftWrapping()
/// let inbox = ReadCursor(store: settings, key: "inbox", overlap: wrapping.dateSpread, longestLookBack: nil)
/// let wraps = Filter(kinds: [.giftWrap], tags: ["p": [me.hexEncodedString()]])
/// for await update in try await pool.subscribe(to: [wraps], resume: inbox) { … }
/// ```
///
/// - **Reading on.** A relay is asked for the events from the newest one it sent up to the end of its stored events,
///   less the overlap, for events that reach a relay later than they're dated; but never from further back than the
///   longest look-back. A relay it hasn't read to the end yet is asked from the longest look-back ago, or for every
///   event when there's none. A filter's own `since`, when it's later, stands.
/// - **Moving on.** Only at a relay's end of stored events, to the newest event the relay sent, never past the
///   device's date and never back. A socket that drops before the end leaves it where it was, and so does an end that
///   may leave older events unsent: one after a filter got as many stored events as the relay sends for it, its
///   `limit` or, without one, the relay's ``RelayLimits/defaultLimit``, either within its ``RelayLimits/maxLimit``.
///   A ``RelayPool`` takes these from what each relay publishes about itself, as it has read it when the end comes:
///   an end that comes before the pool's first read of it ends waits for that read, and leaves the cursor where it was
///   until then, or, for a relay the pool lets go first, until a pool reads it. It takes 500 for each one a relay
///   leaves out, and for both when it can't read them, as a ``Relay`` subscribed on its own does. On every new socket,
///   a subscription asks again from where the cursor got to, and gets for each filter only the newest stored events
///   the relay sends for it. So while a relay holds more than it sends from ``since(for:now:)`` on, as when an inbox
///   gets more wraps over its overlap than a relay sends, every end keeps the cursor where it was, and the older
///   events never come, on any socket. The relay logs a notice each time it keeps the cursor for this: read those
///   events then with a paged ``RelayPool/fetch(_:on:pageSize:after:)`` of the same filters on that relay, from
///   ``since(for:now:)``.
/// - **Keeping.** One value in the store, under the key, holding for each relay's URL the second it was read to: no
///   events, keys or words. Remove the key from the store to forget where reading got to, as when the app wipes its
///   data.
///
/// Make one cursor for each key and share it among the subscriptions that read on with it: two cursors over one key of
/// one store would each write over what the other wrote.
public final class ReadCursor: Sendable {
    private let store: any KeyValueStore
    private let key: String
    private let overlap: Duration
    private let longestLookBack: Duration?
    /// Keeps each change to the stored value whole: relays move on at once, each from its own actor.
    private let changing = Mutex(())

    /// Creates a cursor kept in `store` under `key`.
    ///
    /// - Parameters:
    ///   - store: Where the cursor keeps the second each relay was read to.
    ///   - key: The key it keeps them under, one of the app's own for what the subscription reads, such as `"inbox"`.
    ///   - overlap: How far before the newest event read a relay is asked again from, for events that reach a relay
    ///     after events dated later than them; 30 minutes by default. Gift wraps are dated up to
    ///     ``GiftWrapping/dateSpread`` back, so a subscription to them overlaps that much. A longest look-back shorter
    ///     than the overlap cuts it.
    ///   - longestLookBack: How far back a relay is asked from at most, however long ago it was read, and from where
    ///     one never read is asked; a day by default. `nil` to ask a relay never read for every event it holds, as
    ///     when restoring a person's own events on a new device, and a relay read before from where it got to however
    ///     long ago that was, as an inbox of gift wraps does.
    public init(
        store: any KeyValueStore,
        key: String,
        overlap: Duration = .seconds(1_800),
        longestLookBack: Duration? = .seconds(86_400)
    ) {
        self.store = store
        self.key = key
        self.overlap = max(.zero, overlap)
        self.longestLookBack = longestLookBack.map { max(.zero, $0) }
    }

    /// The date to ask the relay at `relay` for events from: the newest it sent before its last end of stored events,
    /// less the overlap, and no earlier than the longest look-back before `now`; the longest look-back before `now`
    /// for a relay never read to the end; and `nil`, for every event, when there's no longest look-back either.
    ///
    /// - Parameters:
    ///   - relay: The relay's URL.
    ///   - now: The device's date.
    public func since(for relay: URL, now: Date) -> Date? {
        let earliest = longestLookBack.map { now.addingTimeInterval(-$0.timeInterval) }
        guard let readTo = readings()[relay.absoluteString] else { return earliest }
        let readDate = min(Date(timeIntervalSince1970: TimeInterval(readTo)), now)
        let start = readDate.addingTimeInterval(-overlap.timeInterval)
        return earliest.map { max($0, start) } ?? start
    }

    /// Moves the relay at `relay` on to `date`, at the end of its stored events: to the newest event it sent, in whole
    /// seconds and no later than `now`. A date no later than where it was read to already changes nothing.
    ///
    /// - Parameters:
    ///   - relay: The relay's URL.
    ///   - date: The date of the newest event the relay sent.
    ///   - now: The device's date, which the cursor never moves past, whatever date a relay's event carries.
    public func advance(_ relay: URL, to date: Date, now: Date) {
        let seconds = Int64(min(date, now).timeIntervalSince1970.rounded(.down))
        changing.withLock { _ in
            var readings = readings()
            guard readings[relay.absoluteString].map({ $0 < seconds }) ?? true else { return }
            readings[relay.absoluteString] = seconds
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            guard let data = try? encoder.encode(readings) else { return }
            store.save(data, to: key)
        }
    }

    /// `filters` as a request to the relay at `relay` reads them on from the cursor: each one's `since` no earlier
    /// than the cursor's.
    func resumed(_ filters: [Filter], on relay: URL, now: Date) -> [Filter] {
        guard let since = since(for: relay, now: now) else { return filters }
        return filters.map { filter in
            var resumed = filter
            resumed.since = filter.since.map { max($0, since) } ?? since
            return resumed
        }
    }

    /// The second each relay was read to, by URL; none when the stored value can't be read, so the next move on writes
    /// a fresh one.
    private func readings() -> [String: Int64] {
        guard let data = store.load(key) else { return [:] }
        return (try? JSONDecoder().decode([String: Int64].self, from: data)) ?? [:]
    }
}

/// One relay's answer to a subscription that reads on with a cursor: the newest event the relay sent, and how many
/// stored events each filter got since the request went out, so that the cursor moves on only at an end of stored
/// events that leaves nothing older unsent.
struct CursorReading {
    /// What came of an end of stored events.
    enum End: Equatable {
        /// The cursor moved on, or stayed where an earlier end had moved it: the relay sent nothing newer.
        case readOn
        /// The relay has sent no event, so the cursor stays where it was.
        case nothingSent
        /// A filter got as many stored events as the relay sends for it, so older ones may be unsent, and the
        /// cursor stays where it was.
        case mayHaveMore
        /// What the relay sends for a filter isn't known yet, so the end is judged once it is, and the cursor stays
        /// where it was until then.
        case awaitingLimits
    }

    let cursor: ReadCursor
    /// The relay's URL.
    let relay: URL
    /// The request's filters, as the relay was sent them.
    let filters: [Filter]
    /// The date of the newest event the relay sent the subscription.
    private var newest: Date?
    /// For each filter, how many events matching it the relay sent since the request went out.
    private var counts: [Int]
    /// The last end of stored events that came before the relay's limits were known, to judge once they are: the
    /// newest event the relay had sent by then, and how many each filter got.
    private var awaitingEnd: (newest: Date, counts: [Int])?

    /// The reading of `relay` by a request with `filters`, none of its events sent yet.
    init(_ cursor: ReadCursor, relay: URL, filters: [Filter]) {
        self.cursor = cursor
        self.relay = relay
        self.filters = filters
        counts = Array(repeating: 0, count: filters.count)
    }

    /// Notes an event the relay sent the subscription, a copy of one it sent before included.
    mutating func note(_ event: Event) {
        newest = max(newest ?? event.createdAt, event.createdAt)
        for (index, filter) in filters.enumerated() where filter.matches(event) {
            counts[index] += 1
        }
    }

    /// Takes the relay's end of stored events at `now`: moves the cursor on to the newest event the relay sent,
    /// unless it may have left older ones unsent, as `limits`, those the relay keeps to, say of what it sends for each
    /// filter; or, with no limits known yet, keeps the end to judge once they are. It counts the next end's stored
    /// events afresh.
    mutating func end(at now: Date, within limits: RelayLimits?) -> End {
        defer { restart() }
        guard let newest else { return .nothingSent }
        guard let limits else {
            awaitingEnd = (newest, counts)
            return .awaitingLimits
        }
        awaitingEnd = nil
        return judge(newest: newest, counts: counts, within: limits, at: now)
    }

    /// Judges the end that came before the relay's limits were known, now that they are, `limits`, at `now`; `nil`
    /// when no end waits for them.
    mutating func judgeAwaitingEnd(within limits: RelayLimits, at now: Date) -> End? {
        guard let awaitingEnd else { return nil }
        self.awaitingEnd = nil
        return judge(newest: awaitingEnd.newest, counts: awaitingEnd.counts, within: limits, at: now)
    }

    /// Moves the cursor on to `newest` at `now`, unless a filter got, as `counts` give them, as many stored events as
    /// `limits` say the relay sends for it.
    private func judge(newest: Date, counts: [Int], within limits: RelayLimits, at now: Date) -> End {
        let caps = filters.map(limits.mostStoredEvents(for:))
        guard zip(caps, counts).allSatisfy({ cap, count in count < cap }) else { return .mayHaveMore }
        cursor.advance(relay, to: newest, now: now)
        return .readOn
    }

    /// The socket that carried the request is gone: the next one's stored events are counted afresh.
    mutating func restart() {
        counts = Array(repeating: 0, count: filters.count)
    }
}
