import Foundation
import NamusKitNostr

/// Relays standing for several in-memory ones, as a pool does: each event goes to those the plan names, every one by
/// default, and the verdict is the plan's on their answers. It reads from the first, the app's relay.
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
        var verdicts: [(url: URL, verdict: PublishVerdict)] = []
        for relay in members where (plan.relays?.contains(relay.url) ?? true) || needed.contains(relay.url) {
            var own = plan
            own.relays = [relay.url]
            own.acceptance = .anyOne
            let result = await relay.publish(event, plan: own)
            outcomes.merge(result.outcomes) { $1 }
            verdicts.append((relay.url, result.verdict))
        }
        return PublishResult(eventID: event.id, outcomes: outcomes, verdict: Self.verdict(of: verdicts, plan: plan))
    }

    /// The plan's verdict on each relay's: any one accepting for `anyOne`, else the first held, else the first; each
    /// needed one accepting for the others, else the first needed one that didn't.
    private static func verdict(
        of verdicts: [(url: URL, verdict: PublishVerdict)],
        plan: PublishPlan
    ) -> PublishVerdict {
        func isTaken(_ verdict: PublishVerdict) -> Bool {
            if case .accepted = verdict { true } else { false }
        }
        switch plan.acceptance {
        case .anyOne:
            if verdicts.contains(where: { isTaken($0.verdict) }) { return .accepted }
            if let held = verdicts.first(where: { if case .held = $0.verdict { true } else { false } }) {
                return held.verdict
            }
            return verdicts.first?.verdict ?? .retry(after: nil)
        case .all:
            return verdicts.first { !isTaken($0.verdict) }?.verdict ?? .accepted
        case .these(let urls):
            for url in urls.sorted(by: { $0.absoluteString < $1.absoluteString }) {
                guard let verdict = verdicts.first(where: { $0.url == url })?.verdict else { return .retry(after: nil) }
                if !isTaken(verdict) { return verdict }
            }
            return .accepted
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
