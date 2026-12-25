import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitTesting
import Testing

/// When watches are renewed and tried again, on the manual clock: a quarter of a lifetime before each ends, after the
/// backoff's waits when a request fails, after the matcher's own wait when it rate-limits, and from the start again
/// once a watch has ended; one pass at a time.
extension SavedSearchRelayAlertsTests {
    // MARK: Renewing

    /// 22½ days, in seconds: when a 30-day watch has a quarter of its lifetime left.
    static let renewalWait = 1_944_000

    /// A policy whose retries wait `seconds`, then twice as long each time, with no jitter.
    static func retrying(after seconds: Int) -> SavedSearchRelayAlerts.Policy {
        SavedSearchRelayAlerts.Policy(
            retry: Backoff(initialDelay: .seconds(seconds), maximumDelay: .seconds(30 * day), jitter: 0)
        )
    }

    /// When the watch in the matcher's `index`th request ends, in whole seconds since 1970.
    func expiry(_ index: Int) throws -> Int {
        let request = try #require(matcher.server.requests.dropFirst(index).first)
        let fields = try #require(try JSONSerialization.jsonObject(with: request.body) as? [String: Any])
        return try #require(fields["expires"] as? Int)
    }

    @Test("A watch is renewed for another lifetime once a quarter of its lifetime is left")
    func renewsAQuarterOfItsLifetimeBeforeItEnds() async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait)])

        clock.advance(by: .seconds(Self.renewalWait))
        await clock.waitForStartedSleeps(count: 2)

        #expect(requests() == ["PUT /watch/v1/bikes", "PUT /watch/v1/bikes"])
        #expect(try expiry(1) == Self.start + Self.renewalWait + 30 * Self.day)
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait)])
        withExtendedLifetime(alerts) {}
    }

    @Test func renewsAtTheConfiguredPoint() async throws {
        let alerts = alerts(policy: SavedSearchRelayAlerts.Policy(lifetimeLeftAtRenewal: 0.5))
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)

        #expect(clock.pendingWaits == [.seconds(15 * Self.day)])
        withExtendedLifetime(alerts) {}
    }

    @Test("Alerts the app releases leave no wait behind")
    func releasedAlertsLeaveNoWaitBehind() async throws {
        var alerts: SavedSearchRelayAlerts? = alerts()
        await alerts?.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)

        alerts = nil

        #expect(await eventually { clock.sleeperCount == 0 })
    }

    @Test("A renewal that fails is tried again after the backoff's waits, and once it's made the next is a lifetime on")
    func aFailedRenewalIsTriedAgainAfterTheBackoff() async throws {
        let alerts = alerts(policy: Self.retrying(after: 60))
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)
        matcher.setDown(true)

        clock.advance(by: .seconds(Self.renewalWait))
        await clock.waitForStartedSleeps(count: 2)
        #expect(clock.pendingWaits == [.seconds(60)])
        clock.advance(by: .seconds(60))
        await clock.waitForStartedSleeps(count: 3)
        #expect(clock.pendingWaits == [.seconds(120)])

        matcher.setDown(false)
        clock.advance(by: .seconds(120))
        await clock.waitForStartedSleeps(count: 4)
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait)])
        #expect(try expiry(matcher.server.requests.count - 1) == Self.start + Self.renewalWait + 180 + 30 * Self.day)
        withExtendedLifetime(alerts) {}
    }

    @Test("A renewal the matcher rate-limits waits as long as the matcher asks, when that's longer than the backoff")
    func aRateLimitedRenewalWaitsAsTheMatcherAsks() async throws {
        let alerts = alerts(policy: Self.retrying(after: 60))
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)
        matcher.server.enqueue(.status(429, headers: ["Retry-After": "600"]))

        clock.advance(by: .seconds(Self.renewalWait))
        await clock.waitForStartedSleeps(count: 2)

        #expect(clock.pendingWaits == [.seconds(600)])
        withExtendedLifetime(alerts) {}
    }

    @Test("A watch whose renewals failed until it ended is registered again, and renewed from then on")
    func aLapsedWatchIsRegisteredAgain() async throws {
        // The first try again comes 8 days after the renewal fails: a day after the watch ended.
        let alerts = alerts(policy: Self.retrying(after: 8 * Self.day))
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)
        matcher.server.enqueue(.status(403))

        clock.advance(by: .seconds(Self.renewalWait))
        await clock.waitForStartedSleeps(count: 2)
        clock.advance(by: .seconds(8 * Self.day))
        await clock.waitForStartedSleeps(count: 3)

        #expect(requests() == ["PUT /watch/v1/bikes", "PUT /watch/v1/bikes", "PUT /watch/v1/bikes"])
        #expect(try expiry(2) == Self.start + Self.renewalWait + 8 * Self.day + 30 * Self.day)
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait)])
        withExtendedLifetime(alerts) {}
    }

    @Test("A first registration that fails, as before the app has a pass to give, is tried again after the backoff")
    func aFailedRegistrationIsTriedAgain() async throws {
        let passes = RefusingPasses(refusals: 1)
        let alerts = alerts(policy: Self.retrying(after: 60)) { _ in try passes.pass() }

        await alerts.sync([Self.search("bikes")])
        #expect(requests() == [])
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(60)])

        clock.advance(by: .seconds(60))
        await clock.waitForStartedSleeps(count: 2)
        #expect(requests() == ["PUT /watch/v1/bikes"])
        withExtendedLifetime(alerts) {}
    }

    @Test("A removal that fails is tried again after the backoff, and a sync meanwhile doesn't hurry it")
    func aFailedRemovalIsTriedAgainAfterTheBackoff() async throws {
        let alerts = alerts(policy: Self.retrying(after: 60))
        await alerts.sync([Self.search("bikes")])
        matcher.server.enqueue(.status(403))

        await alerts.sync([])
        await alerts.sync([])
        #expect(requests(from: 1) == ["DELETE /watch/v1/bikes"])

        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(60)])
        clock.advance(by: .seconds(60))
        await matcher.server.waitForRequests(count: 3)
        // A sync follows the try under way, so once it returns there's nothing left to wait for.
        await alerts.sync([])
        #expect(requests(from: 1) == ["DELETE /watch/v1/bikes", "DELETE /watch/v1/bikes"])
        #expect(clock.sleeperCount == 0)
    }

    @Test("A search wanted again before its failed removal is tried again is left as the matcher keeps it")
    func aSearchWantedAgainBeforeItsRemovalIsTriedAgainIsKept() async throws {
        let alerts = alerts(policy: Self.retrying(after: 60))
        await alerts.sync([Self.search("bikes")])
        matcher.server.enqueue(.status(403))
        await alerts.sync([])
        await alerts.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)
        #expect(clock.pendingWaits == [.seconds(60)])

        clock.advance(by: .seconds(60))
        await clock.waitForStartedSleeps(count: 4)

        // Nothing is owed once the try is due: the matcher kept the watch, so the next wait is its renewal's.
        #expect(requests() == ["PUT /watch/v1/bikes", "DELETE /watch/v1/bikes"])
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait - 60)])
        withExtendedLifetime(alerts) {}
    }

    @Test("A sync while another is under way waits for it, so each search is registered once")
    func aSyncWaitsForTheOneUnderWay() async throws {
        let passes = HeldPasses()
        let alerts = alerts { _ in await passes.pass() }
        let first = Task { await alerts.sync([Self.search("bikes")]) }
        #expect(await eventually { passes.asks == 1 })

        let second = Task { await alerts.sync([Self.search("bikes")]) }
        await settle()
        #expect(passes.asks == 1)

        passes.open()
        await first.value
        await second.value
        #expect(requests() == ["PUT /watch/v1/bikes"])
    }
}
