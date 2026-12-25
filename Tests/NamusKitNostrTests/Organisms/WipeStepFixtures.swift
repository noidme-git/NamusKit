import Foundation
import NamusKitCore
@testable import NamusKitNostr
import NamusKitTesting
import Synchronization

/// The steps a wipe erased the device with, in the order they ran.
final class Erasures: Sendable {
    private let ran = Mutex<[String]>([])

    /// The IDs of the erase steps that ran.
    var steps: [String] {
        ran.withLock { $0 }
    }

    /// An erase step that records its ID when it runs.
    func step(_ id: String) -> DataWipe.Step {
        DataWipe.Step(id) { self.ran.withLock { $0.append(id) } }
    }
}

/// Several in-memory relays behind one ``RelayService``, as a pool's relays are: a publish goes to each relay its plan
/// names, or to every one, and its verdict is the plan's on their answers, as far as these tests need it: accepted when
/// the relays it needs accepted it, and otherwise the first of their other verdicts.
struct InMemoryRelays: RelayService {
    let relays: [InMemoryRelay]

    init(_ urls: [URL], now: @escaping @Sendable () -> Date) {
        relays = urls.map { InMemoryRelay(url: $0, now: now) }
    }

    /// The relay at `url`.
    subscript(url: URL) -> InMemoryRelay {
        relays.first { $0.url == url }!
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let needed = plan.acceptance.relays
        let chosen = relays.filter { (plan.relays?.contains($0.url) ?? true) || needed.contains($0.url) }
        var outcomes: [URL: PublishOutcome] = [:]
        var verdicts: [PublishVerdict] = []
        for relay in chosen {
            let result = await relay.publish(event, plan: PublishPlan(relays: [relay.url], heldAnswer: plan.heldAnswer))
            outcomes.merge(result.outcomes) { first, _ in first }
            verdicts.append(result.verdict)
        }
        let missing = needed.subtracting(chosen.map(\.url))
        let isAnyOneEnough = plan.acceptance == .anyOne
        let verdict: PublishVerdict = if chosen.isEmpty || !missing.isEmpty {
            .retry(after: nil)
        } else if isAnyOneEnough ? verdicts.contains(.accepted) : verdicts.allSatisfy({ $0 == .accepted }) {
            .accepted
        } else {
            verdicts.first { $0 != .accepted } ?? .retry(after: nil)
        }
        return PublishResult(eventID: event.id, outcomes: outcomes, verdict: verdict)
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await relays[0].subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {
        for relay in relays {
            await relay.unsubscribe(subscription)
        }
    }

    func connectedRelays() async -> Set<URL> {
        var connected: Set<URL> = []
        for relay in relays {
            connected.formUnion(await relay.connectedRelays())
        }
        return connected
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await relays[0].fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}

/// A relay whose publish ends only when the test ends it, cancelled or not, and then unanswered, as a relay's publish
/// ends once the step that sent it is cancelled.
final class LateRelays: RelayService {
    private let publishes = AsyncStream<Void>.makeStream()
    private let waiting = Mutex<CheckedContinuation<Void, Never>?>(nil)

    /// Returns once a publish is waiting for the test to end it.
    func waitForPublish() async {
        var iterator = publishes.stream.makeAsyncIterator()
        _ = await iterator.next()
    }

    /// Ends the publish that's waiting, unanswered.
    func end() {
        waiting.withLock { $0.take() }?.resume()
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        await withCheckedContinuation { continuation in
            waiting.withLock { $0 = continuation }
            publishes.continuation.yield()
        }
        return PublishResult(eventID: event.id, outcomes: [:], verdict: .retry(after: nil))
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await InMemoryRelay(url: relayURL).subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {}

    func connectedRelays() async -> Set<URL> {
        []
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await InMemoryRelay(url: relayURL).fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}

/// Relays that never answer a publish: each waits on the test's clock until the step that sent it is cancelled.
final class UnansweringRelays: RelayService {
    private let clock: ManualClock
    private let sent = Mutex<[Event]>([])

    init(clock: ManualClock) {
        self.clock = clock
    }

    /// The events sent, in order.
    var published: [Event] {
        sent.withLock { $0 }
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        sent.withLock { $0.append(event) }
        try? await clock.sleep(for: .seconds(60 * 60))
        return PublishResult(eventID: event.id, outcomes: [:], verdict: .retry(after: nil))
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await InMemoryRelay(url: relayURL).subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {}

    func connectedRelays() async -> Set<URL> {
        []
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await InMemoryRelay(url: relayURL).fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}
