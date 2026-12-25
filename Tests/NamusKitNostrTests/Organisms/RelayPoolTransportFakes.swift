import Foundation
import NamusKitNostr
import NamusKitSync
import Synchronization

/// Relays whose first answers are lost on the way back: the relay takes each event, but its OK never comes, as when
/// a connection drops just after a send. Later sends get the relay's own answers.
final class LosingAnswers: RelayService, Sendable {
    let relay: InMemoryRelay
    private let remaining: Mutex<Int>

    /// Relays standing for `relay`, losing its first `count` answers.
    init(_ relay: InMemoryRelay, count: Int) {
        self.relay = relay
        remaining = Mutex(count)
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let result = await relay.publish(event, plan: plan)
        let isLost = remaining.withLock { count in
            defer { count -= 1 }
            return count > 0
        }
        guard isLost else { return result }
        return PublishResult(eventID: event.id, outcomes: [relay.url: .timedOut], verdict: .retry(after: nil))
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await relay.subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {
        await relay.unsubscribe(subscription)
    }

    func connectedRelays() async -> Set<URL> {
        await relay.connectedRelays()
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await relay.fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}

/// Relays that give each publish the next verdict of a script, with its rate limit, then retries, and record what
/// they're sent: for the verdicts a pool reaches before sending, which a relay never answers.
final class ScriptedRelays: RelayService, Sendable {
    /// One publish's verdict, and whether it's a rate limit.
    struct Answer: Sendable {
        let verdict: PublishVerdict
        var rateLimit: PublishResult.RateLimit?
    }

    private struct State {
        var answers: [Answer]
        var events: [Event] = []
        var plans: [PublishPlan] = []
    }

    private let state: Mutex<State>

    /// Relays answering with `verdicts`, in order, none a rate limit.
    convenience init(_ verdicts: [PublishVerdict]) {
        self.init(answers: verdicts.map { Answer(verdict: $0) })
    }

    /// Relays answering with `answers`, in order.
    init(answers: [Answer]) {
        state = Mutex(State(answers: answers))
    }

    /// The events published, in order.
    var events: [Event] { state.withLock(\.events) }

    /// The plan of each publish, in order.
    var plans: [PublishPlan] { state.withLock(\.plans) }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let answer = state.withLock { state in
            state.events.append(event)
            state.plans.append(plan)
            return state.answers.isEmpty ? Answer(verdict: .retry(after: nil)) : state.answers.removeFirst()
        }
        return PublishResult(eventID: event.id, outcomes: [:], verdict: answer.verdict, rateLimit: answer.rateLimit)
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        throw .invalidSubscriptionID
    }

    func unsubscribe(_ subscription: Subscription) async {}

    func connectedRelays() async -> Set<URL> {
        [relayURL]
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        throw .noRelayAnswered
    }
}

/// A direct link to a nearby device that takes every item and keeps none: what it took is lost if no receipt follows.
final class DroppingLink: Outbox.Transport {
    private let sent = Mutex(0)

    /// How many items it took.
    var sentCount: Int { sent.withLock { $0 } }

    var keepsAcceptedItems: Bool { false }

    func canCarry(_ item: Outbox.Item) async -> Bool { true }

    func send(_ item: Outbox.Item) async -> Outbox.SendOutcome {
        sent.withLock { $0 += 1 }
        return .accepted
    }
}

/// Relays that give every publish one verdict while the task that publishes is cancelled, as when an outbox's send
/// runs out of time just as the relays answer.
struct CancellingRelays: RelayService {
    let verdict: PublishVerdict

    /// Relays answering `verdict`.
    init(_ verdict: PublishVerdict) {
        self.verdict = verdict
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        withUnsafeCurrentTask { $0?.cancel() }
        return PublishResult(eventID: event.id, outcomes: [:], verdict: verdict)
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        throw .invalidSubscriptionID
    }

    func unsubscribe(_ subscription: Subscription) async {}

    func connectedRelays() async -> Set<URL> {
        [relayURL]
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        throw .noRelayAnswered
    }
}
