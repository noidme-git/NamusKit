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
    /// - Parameters:
    ///   - filters: Which events to deliver: those matching any of them.
    ///   - urls: The relays to subscribe on, or `nil` for every one.
    ///   - id: The subscription's ID, at most 64 characters, or `nil` for a random one.
    /// - Throws: ``NostrError/invalidSubscriptionID`` for an empty or overlong ID.
    func subscribe(to filters: [Filter], on urls: Set<URL>?, id: String?) async throws(NostrError) -> Subscription

    /// Closes a subscription on every relay it's open on, and ends its sequence. Does nothing for one already closed,
    /// or replaced by a newer one with the same ID.
    func unsubscribe(_ subscription: Subscription) async

    /// The relays connected now, so a reader can tell "nothing is stored" from "no relay answered".
    func connectedRelays() async -> Set<URL>

    /// The relays that take an event now or once their socket opens, so a writer can tell whether to send now or wait:
    /// by default, those connected.
    func relaysTakingEvents() async -> Set<URL>
}

extension RelayService {
    /// The relays connected now, as a service that can't tell a relay connecting from one that isn't names them.
    public func relaysTakingEvents() async -> Set<URL> {
        await connectedRelays()
    }
}
