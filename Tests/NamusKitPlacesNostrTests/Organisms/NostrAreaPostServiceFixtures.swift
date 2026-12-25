import Foundation
import NamusKitCore
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr
import NamusKitTesting
import Synchronization

/// The people, places and words the service's suites share.
enum ServiceSample {
    /// The app's own relay.
    static let relayURL = URL(string: "wss://relay.example.com")!
    /// A public relay posts are copied to.
    static let mirrorURL = URL(string: "wss://mirror.example.org")!
    /// The person who posts.
    static let alice = PrivateKey(testSeed: "alice")
    /// A neighbour who posts too.
    static let bob = PrivateKey(testSeed: "bob")
    /// Where the person posts from.
    static let here = Geohash(rawValue: "u4pruy")!
    /// A cell far from the cover.
    static let farAway = Geohash(rawValue: "9q8yyk")!
    /// The answer that means the app's relay holds a post for review.
    static let held = RelayReason.Pattern(code: .restricted, wordsStartingWith: "held")

    /// A post's scope: its cell from 3 to 6 long.
    static func scope(_ cell: Geohash = here) -> AreaScope {
        AreaScope(cell, lengths: 3...6)
    }

    /// The cells read: the 4-long cell around ``here``.
    static let cover = AreaCover(cells: [Geohash(rawValue: "u4pr")!])

    /// A notice to publish.
    static func draft(
        _ text: String = "Found: a blue umbrella",
        persistence: AreaPost<Notice>.Persistence = .stored,
        in scope: AreaScope = scope(),
        topics: Set<String> = [],
        labels: Set<String> = [],
        expiringAt expirationDate: Date? = nil
    ) -> AreaPost<Notice>.Draft {
        AreaPost<Notice>.Draft(
            body: Notice(text: text), scope: scope, persistence: persistence, topics: topics, labels: labels,
            expirationDate: expirationDate
        )
    }

    /// A write key.
    static func writeKey(_ text: String) -> AreaPost<Notice>.WriteKey {
        AreaPost<Notice>.WriteKey(rawValue: text)!
    }

    /// A replaceable post's key.
    static func key(_ text: String) -> AreaPost<Notice>.Key {
        AreaPost<Notice>.Key(rawValue: text)!
    }

    /// The person a key is, as the neutral mapping names them.
    static func person(_ key: PrivateKey) -> PersonID {
        PersonKeys.npub.person(for: key.publicKey)!
    }
}

/// A test's clock, store and app relay, and the notice feed's service over them.
struct ServiceHarness {
    let clock: ManualClock
    let store: any FileStore
    let relay: InMemoryRelay

    init(clock: ManualClock = ManualClock(), store: any FileStore = InMemoryFileStore()) {
        self.clock = clock
        self.store = store
        relay = InMemoryRelay(url: ServiceSample.relayURL, now: { clock.date })
    }

    /// The service of the notice feed, written through `mapping`, signed by `key` unless `signing` is given, over
    /// `relays`, the app relay by default, publishing to the app relay, and mining on `miningClock`, the test's clock
    /// by default.
    func service(
        mapping: AreaEventMapping<NoticeCodec> = AreaEventMapping(codec: NoticeCodec()),
        signedBy key: PrivateKey = ServiceSample.alice,
        signing: AreaSigning? = nil,
        over relays: (any RelayService)? = nil,
        configuration: NostrAreaPostService<NoticeCodec>.Configuration = .init(relays: [ServiceSample.relayURL]),
        miningOn miningClock: (any Clock<Duration>)? = nil,
        log: Log = .disabled
    ) -> NostrAreaPostService<NoticeCodec> {
        let miningClock: any Clock<Duration> = miningClock ?? clock
        return NostrAreaPostService(
            mapping: mapping,
            relays: relays ?? relay,
            signing: signing ?? .single(FakeSigner(key)),
            store: store,
            configuration: configuration,
            clock: miningClock,
            now: { [clock] in clock.date },
            log: log
        )
    }
}

/// Mining's clock over a test's: the first time mining reads it after it starts, at the end of its first round of
/// tries, the test's clock moves on by `duration`, as on a phone that takes that long to mine, so the service and the
/// relay see the time pass too. Later readings, a second run's among them, read the test's clock as it is.
final class MiningClock: Clock, Sendable {
    typealias Instant = TestInstant

    let clock: ManualClock
    let duration: Duration
    private let readings = Mutex(0)

    init(over clock: ManualClock, taking duration: Duration) {
        self.clock = clock
        self.duration = duration
    }

    var now: TestInstant {
        let reading = readings.withLock { count in
            count += 1
            return count
        }
        if reading == 2 {
            clock.advance(by: duration)
        }
        return clock.now
    }

    var minimumResolution: Duration {
        .zero
    }

    func sleep(until deadline: TestInstant, tolerance: Duration? = nil) async throws {
        try await clock.sleep(until: deadline, tolerance: tolerance)
    }
}

/// Relays standing for several in-memory ones, as a pool does: each event goes to those the plan names, every one by
/// default, and the verdict is the plan's on their answers, with the rate limit of the relay it comes from. It reads
/// from the first, and records the subscriptions it opens and closes.
final class RelayGroup: RelayService {
    let members: [InMemoryRelay]
    private let subscriptions = Mutex<(opened: [String], closed: [String])>(([], []))

    init(_ members: [InMemoryRelay]) {
        self.members = members
    }

    /// The IDs of the subscriptions opened through the group, in order.
    var subscribed: [String] {
        subscriptions.withLock { $0.opened }
    }

    /// The IDs of the subscriptions closed through the group, in order.
    var unsubscribed: [String] {
        subscriptions.withLock { $0.closed }
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        var needed: Set<URL> = []
        if case .these(let urls) = plan.acceptance {
            needed = urls
        }
        var outcomes: [URL: PublishOutcome] = [:]
        var results: [(url: URL, result: PublishResult)] = []
        for relay in members where (plan.relays?.contains(relay.url) ?? true) || needed.contains(relay.url) {
            var own = plan
            own.relays = [relay.url]
            own.acceptance = .anyOne
            let result = await relay.publish(event, plan: own)
            outcomes.merge(result.outcomes) { $1 }
            results.append((relay.url, result))
        }
        let decision = Self.decision(of: results, plan: plan)
        return PublishResult(
            eventID: event.id, outcomes: outcomes, verdict: decision.verdict, rateLimit: decision.rateLimit
        )
    }

    /// The plan's verdict on each relay's result, with the rate limit of the relay it's that one's: any one accepting
    /// for `anyOne`, else the first held, else the first; each needed one accepting for the others, else the first
    /// needed one that didn't.
    private static func decision(
        of results: [(url: URL, result: PublishResult)],
        plan: PublishPlan
    ) -> (verdict: PublishVerdict, rateLimit: PublishResult.RateLimit?) {
        func isTaken(_ result: PublishResult) -> Bool {
            if case .accepted = result.verdict { true } else { false }
        }
        func decided(by result: PublishResult) -> (verdict: PublishVerdict, rateLimit: PublishResult.RateLimit?) {
            (result.verdict, result.rateLimit)
        }
        switch plan.acceptance {
        case .anyOne:
            if results.contains(where: { isTaken($0.result) }) { return (.accepted, nil) }
            if let held = results.first(where: { if case .held = $0.result.verdict { true } else { false } }) {
                return decided(by: held.result)
            }
            return results.first.map { decided(by: $0.result) } ?? (.retry(after: nil), nil)
        case .all:
            return results.first { !isTaken($0.result) }.map { decided(by: $0.result) } ?? (.accepted, nil)
        case .these(let urls):
            for url in urls.sorted(by: { $0.absoluteString < $1.absoluteString }) {
                guard let result = results.first(where: { $0.url == url })?.result else {
                    return (.retry(after: nil), nil)
                }
                if !isTaken(result) { return decided(by: result) }
            }
            return (.accepted, nil)
        }
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        let subscription = try await members[0].subscribe(to: filters, on: urls, id: id, resume: cursor)
        subscriptions.withLock { $0.opened.append(subscription.id) }
        return subscription
    }

    func unsubscribe(_ subscription: Subscription) async {
        subscriptions.withLock { $0.closed.append(subscription.id) }
        await members[0].unsubscribe(subscription)
    }

    func connectedRelays() async -> Set<URL> {
        var connected: Set<URL> = []
        for relay in members {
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
        try await members[0].fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}

/// Relays standing for others, where a test scripts the next answers of relays a plan doesn't need: while an answer is
/// queued for a relay, the next event a plan names it for doesn't go there, and the answer stands for the relay's own,
/// an outcome or a pool's health deferring the event. Everything else goes to the relays underneath, which give the
/// verdict and its rate limit.
final class ScriptedAnswers: RelayService {
    /// What stands for a relay's answer to one event.
    enum Answer: Sendable {
        /// The relay's answer.
        case outcome(PublishOutcome)
        /// The event deferred at the relay for its health, with why and the wait until it takes writes again.
        case deferral(PublishResult.Deferral)
    }

    let relays: any RelayService
    private let script = Mutex<[URL: [Answer]]>([:])

    init(_ relays: any RelayService) {
        self.relays = relays
    }

    /// Queues `answers` for the next events a plan names the relay at `url` for, in order.
    func script(_ answers: Answer..., at url: URL) {
        script.withLock { $0[url, default: []] += answers }
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        guard let named = plan.relays else { return await relays.publish(event, plan: plan) }
        let scripted = script.withLock { script in
            var taken: [URL: Answer] = [:]
            for url in named where script[url]?.isEmpty == false {
                taken[url] = script[url]?.removeFirst()
            }
            return taken
        }
        var rest = plan
        rest.relays = named.subtracting(scripted.keys)
        let result = await relays.publish(event, plan: rest)
        var outcomes = result.outcomes
        var deferred = result.deferred
        for (url, answer) in scripted {
            switch answer {
            case .outcome(let outcome): outcomes[url] = outcome
            case .deferral(let deferral): deferred[url] = deferral
            }
        }
        return PublishResult(
            eventID: result.eventID,
            outcomes: outcomes,
            deferred: deferred,
            verdict: result.verdict,
            rateLimit: result.rateLimit
        )
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await relays.subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {
        await relays.unsubscribe(subscription)
    }

    func connectedRelays() async -> Set<URL> {
        await relays.connectedRelays()
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await relays.fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}

/// A relay that ignores the filters a read asks with, as a careless or hostile one may: every subscription and every
/// fetch gets every event the relay underneath holds. It publishes as that relay does.
struct FilterIgnoringRelay: RelayService {
    let relay: any RelayService

    init(_ relay: any RelayService) {
        self.relay = relay
    }

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        await relay.publish(event, plan: plan)
    }

    func subscribe(
        to filters: [Filter],
        on urls: Set<URL>?,
        id: String?,
        resume cursor: ReadCursor?
    ) async throws(NostrError) -> Subscription {
        try await relay.subscribe(to: [Filter()], on: urls, id: id, resume: cursor)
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
        try await relay.fetch([Filter()], on: urls, pageSize: pageSize, after: cursor)
    }
}

extension AreaPost.Publication {
    /// The post, published or held.
    var post: AreaPost {
        switch self {
        case .posted(let post), .held(let post): post
        }
    }

    /// The post when it's published, nil when it's held.
    var posted: AreaPost? {
        if case .posted(let post) = self { post } else { nil }
    }
}
