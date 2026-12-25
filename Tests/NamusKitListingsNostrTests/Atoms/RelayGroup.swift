import Foundation
import NamusKitNostr

/// Relays standing for several in-memory ones, as a pool does: each event goes to those the plan names, every one by
/// default, and the verdict is the plan's on their answers, with the rate limit of the relay it comes from. It reads
/// from the first, the app's relay.
final class RelayGroup: RelayService {
    let members: [InMemoryRelay]

    init(_ members: [InMemoryRelay]) {
        self.members = members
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
        try await members[0].subscribe(to: filters, on: urls, id: id, resume: cursor)
    }

    func unsubscribe(_ subscription: Subscription) async {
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
