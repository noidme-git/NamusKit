import Foundation

/// Where code publishes events and reads them, whatever relays stand behind it: what a reader or a writer takes, so it
/// runs on an app's ``RelayPool`` and, in tests and previews, on an ``InMemoryRelay``.
///
/// ```swift
/// struct Notes {
///     let relays: any RelayService
///
///     func post(_ note: Event) async -> PublishVerdict {
///         await relays.publish(note, plan: PublishPlan()).verdict
///     }
/// }
/// ```
///
/// A publish's answers mean what ``RelayReason/meaning(held:)`` says, under the plan, so every service gives the same
/// ``PublishVerdict`` for the same answers.
public protocol RelayService: Sendable {
    /// Publishes `event` as `plan` says, and returns each relay's answer with the plan's verdict on them.
    ///
    /// - Parameters:
    ///   - event: The event to publish.
    ///   - plan: Which relays to send it to, which of them must accept it, and which answer means held.
    /// - Returns: Each answer, by the URL of the relay it was sent to, and the plan's verdict.
    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult

    /// Subscribes to the events that match any of `filters`, on the chosen relays: each comes once, then the end of
    /// the stored events, then the new ones as they come.
    ///
    /// With a cursor, each relay is asked only for the events since where the cursor has read it to, and the cursor
    /// moves on at the relay's end of its stored events, as ``ReadCursor`` says, so a relaunch reads on from there.
    ///
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on, or `nil` for every one.
    ///   - id: The subscription's ID, at most 64 characters, or `nil` for a random one.
    ///   - cursor: Where to read each relay on from, and to keep how far reading gets, or `nil` for none.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription

    /// Closes a subscription on every relay it's open on, and ends its sequence. Does nothing for one already closed,
    /// or replaced by a newer one with the same ID.
    func unsubscribe(_ subscription: Subscription) async

    /// The relays connected now, so a reader can tell "nothing is stored" from "no relay answered".
    func connectedRelays() async -> Set<URL>

    /// The relays that take an event now or once their socket opens, so a writer can tell whether to send now or wait:
    /// by default, those connected.
    func relaysTakingEvents() async -> Set<URL>

    /// Reads one page of the stored events that match any of `filters`, on the chosen relays: newest first, from where
    /// the page `cursor` came with stopped.
    ///
    /// Each event comes once across the pages of one fetch, whichever relays hold it and however many events share
    /// its second, as the cursor holds the events of the second it stops at. Every event is read but the rest of a
    /// second that holds more events than a cursor remembers, 380, or than a relay sends for one request, which is
    /// skipped. Keep a page's ``FetchPage/next`` to read on, after a relaunch too, until it's `nil`. A page holds the
    /// events of the relays that answered, so it can lack those only a relay that closed the request, went away or
    /// timed out holds. Events that have expired (NIP-40) are left out of a page once it's cut, so they never end a
    /// fetch early, and a page can hold fewer events than its size, or none, with a cursor to read on. A fetch with any
    /// filter that searches (NIP-50) reads one page, the best matches as the relays rank them, with no cursor, and its
    /// other filters only to that page: fetch a search apart from filters that don't search.
    ///
    /// - Parameters:
    ///   - filters: Which events to read: those matching any of them, within their `since` and `until`. Their own
    ///     `limit` gives way to the page's.
    ///   - urls: The relays to read, or `nil` for every one.
    ///   - pageSize: The most events a page holds, from 1 to 380; others are taken to the nearer of the two.
    ///   - cursor: Where the page starts: the ``FetchPage/next`` of the page before, or `nil` for the newest.
    /// - Throws: ``NostrError/invalidCursor`` for a cursor a fetch of other events gave, or given with a search,
    ///   ``NostrError/noRelayAnswered`` when no chosen relay is connected, or each closes the request or goes away,
    ///   and ``NostrError/cancelled`` when the task is cancelled before the relays have answered; `cursor` still holds
    ///   the place after either of the last two.
    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage
}

extension RelayService {
    /// The relays connected now, as a service that can't tell a relay connecting from one that isn't names them.
    public func relaysTakingEvents() async -> Set<URL> {
        await connectedRelays()
    }
}
