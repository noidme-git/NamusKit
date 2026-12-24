import Foundation
import NamusKitNostr

/// The app's relay pool, reaching for a publish the relays its plan names that the pool has none for, such as a
/// mirror the app has since dropped that a listing's deletion still goes to: each through a relay the app makes for
/// it, started for that one publish and stopped after. Their answers join the pool's, so the caller learns which of
/// them have the event, and never change the plan's verdict, which the pool gives on the relays it has: the relay a
/// listing's change needs, the app's, is one of them.
///
/// Reads, subscriptions and the relays connected are the pool's alone.
struct PoolRelays: RelayService {
    let pool: RelayPool
    /// Makes a relay for a URL the pool has none for, on the app's network route.
    let makeRelay: @Sendable (URL) -> Relay

    func publish(_ event: Event, plan: PublishPlan) async -> PublishResult {
        let result = await pool.publish(event, plan: plan)
        let pooled = Set(await pool.relays.map(\.url))
        let outside = (plan.relays ?? []).subtracting(pooled)
        guard !outside.isEmpty else { return result }
        var outcomes = result.outcomes
        await withTaskGroup(of: (URL, PublishOutcome).self) { group in
            for url in outside {
                let relay = makeRelay(url)
                group.addTask {
                    await relay.start()
                    let outcome = await relay.publish(event)
                    await relay.stop()
                    return (url, outcome)
                }
            }
            for await (url, outcome) in group {
                outcomes[url] = outcome
            }
        }
        return PublishResult(eventID: result.eventID, outcomes: outcomes, verdict: result.verdict)
    }

    func subscribe(to filters: [Filter], on urls: Set<URL>?, id: String?) async throws(NostrError) -> Subscription {
        try await pool.subscribe(to: filters, on: urls, id: id)
    }

    func unsubscribe(_ subscription: Subscription) async {
        await pool.unsubscribe(subscription)
    }

    func connectedRelays() async -> Set<URL> {
        await pool.connectedRelays()
    }

    func fetch(
        _ filters: [Filter],
        on urls: Set<URL>?,
        pageSize: Int,
        after cursor: FetchCursor?
    ) async throws(NostrError) -> FetchPage {
        try await pool.fetch(filters, on: urls, pageSize: pageSize, after: cursor)
    }
}
