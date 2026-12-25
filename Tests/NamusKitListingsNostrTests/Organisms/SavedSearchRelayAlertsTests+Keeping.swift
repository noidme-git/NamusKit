import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitListingsNostr
import NamusKitTesting
import Testing

/// What the alerts keep in their store: each watch as registered, so a relaunch registers nothing twice, removes what
/// it should and renews on time; and what a data wipe does with them: withdraws each from the matcher before anything
/// is erased, and forgets it.
extension SavedSearchRelayAlertsTests {
    // MARK: A relaunch

    @Test func aRelaunchDoesntRegisterTwice() async throws {
        await alerts().sync([Self.search("bikes")])

        await alerts().sync([Self.search("bikes")])

        #expect(requests() == ["PUT /watch/v1/bikes"])
    }

    @Test("After a relaunch, a search removed meanwhile is unregistered")
    func aRelaunchUnregistersASearchRemovedMeanwhile() async throws {
        await alerts().sync([Self.search("bikes")])

        await alerts().sync([])

        #expect(requests() == ["PUT /watch/v1/bikes", "DELETE /watch/v1/bikes"])
    }

    @Test("After a relaunch, a watch is renewed when its saved registration is due, not a lifetime from the relaunch")
    func aRelaunchRenewsByTheSavedDates() async throws {
        await alerts().sync([Self.search("bikes")])
        clock.advance(by: .seconds(10 * Self.day))

        let relaunched = alerts()
        await relaunched.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)

        #expect(requests() == ["PUT /watch/v1/bikes"])
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait - 10 * Self.day)])
        withExtendedLifetime(relaunched) {}
    }

    @Test("A relaunch after a watch ended, while the app was closed, registers it again")
    func aRelaunchAfterAWatchEndedRegistersItAgain() async throws {
        await alerts().sync([Self.search("bikes")])
        clock.advance(by: .seconds(31 * Self.day))

        await alerts().sync([Self.search("bikes")])

        #expect(requests() == ["PUT /watch/v1/bikes", "PUT /watch/v1/bikes"])
        #expect(try expiry(1) == Self.start + 61 * Self.day)
    }

    @Test(
        "A search whose watch changed is registered again: its area, price or frequency, or the app's pass",
        arguments: [
            SavedSearchRelayAlertsTests.search("bikes", price: .init(upper: 600)),
            SavedSearchRelayAlertsTests.search("bikes", area: .region("u281y")),
            SavedSearchRelayAlertsTests.search("bikes", alerts: .daily)
        ]
    )
    func aChangedWatchIsRegisteredAgain(_ changed: SavedSearch) async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("bikes")])

        await alerts.sync([changed])

        #expect(requests() == ["PUT /watch/v1/bikes", "PUT /watch/v1/bikes"])
    }

    @Test func aNewPassIsRegisteredAgain() async throws {
        await alerts().sync([Self.search("bikes")])

        await alerts { _ in Data("a new pass".utf8) }.sync([Self.search("bikes")])

        #expect(requests() == ["PUT /watch/v1/bikes", "PUT /watch/v1/bikes"])
    }

    @Test("A search the app can't give a pass for just now keeps the watch the matcher has")
    func aPassThatCantBeHadKeepsTheWatch() async throws {
        await alerts().sync([Self.search("bikes")])

        let relaunched = alerts(policy: Self.retrying(after: 60)) { _ in throw CancellationError() }
        await relaunched.sync([Self.search("bikes")])
        await clock.waitForSleepers(count: 1)

        #expect(requests() == ["PUT /watch/v1/bikes"])
        #expect(clock.pendingWaits == [.seconds(Self.renewalWait)])
        withExtendedLifetime(relaunched) {}
    }

    @Test("Registrations saved in a form the alerts can't read are left behind, and every search is registered afresh")
    func unreadableRegistrationsStartAfresh() async throws {
        store.save(Data("not a registration".utf8), to: "listings-nostr.saved-search-alerts")

        await alerts().sync([Self.search("bikes")])

        #expect(requests() == ["PUT /watch/v1/bikes"])
    }

    // MARK: A data wipe

    /// A data wipe of the alerts' step alone, noting what's unfinished in `journal`, its time limits on a clock of its
    /// own.
    func wipe(of alerts: SavedSearchRelayAlerts, journal: some KeyValueStore = InMemoryKeyValueStore()) -> DataWipe {
        var registry = Registry()
        alerts.register(into: &registry)
        return DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: journal, clock: ManualClock())
    }

    @Test("The alerts' step withdraws, with a time limit, before the wipe stops or erases anything")
    func theStepWithdraws() {
        var registry = Registry()
        alerts().register(into: &registry, timeLimit: .seconds(20))

        let steps = registry.entries(of: DataWipe.Step.self)

        #expect(steps.map(\.phase) == [.withdraw])
        #expect(steps.map(\.timeLimit) == [.seconds(20)])
    }

    @Test("A data wipe unregisters every watch, stops renewing them, and forgets them")
    func aWipeWithdrawsEveryWatchAndForgetsThem() async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("bikes"), Self.search("cars")])
        await clock.waitForSleepers(count: 1)

        let report = await wipe(of: alerts).run()

        #expect(report.isComplete)
        #expect(requests(from: 2) == ["DELETE /watch/v1/bikes", "DELETE /watch/v1/cars"])
        #expect(clock.sleeperCount == 0)
        await self.alerts().sync([])
        #expect(requests(from: 4) == [])
    }

    @Test("Once a data wipe has withdrawn the watches, a sync, as the app's loop still makes, registers nothing again")
    func aSyncAfterAWipeRegistersNothing() async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("bikes")])
        #expect(await wipe(of: alerts).run().isComplete)

        await alerts.sync([Self.search("bikes")])

        #expect(requests() == ["PUT /watch/v1/bikes", "DELETE /watch/v1/bikes"])
        #expect(store.load("listings-nostr.saved-search-alerts") == nil)
    }

    @Test("A withdrawal the matcher doesn't take leaves the wipe pending and the watch kept, and a resume finishes it")
    func aWithdrawalTheMatcherRefusesLeavesTheWipePending() async throws {
        let alerts = alerts()
        await alerts.sync([Self.search("bikes")])
        let journal = InMemoryKeyValueStore()
        matcher.setDown(true)

        let report = await wipe(of: alerts, journal: journal).run()

        #expect(report.failures.map(\.phase) == [.withdraw])
        // After a relaunch the wipe is still pending, and the alerts still know the watch to withdraw.
        matcher.setDown(false)
        let relaunched = wipe(of: self.alerts(), journal: journal)
        #expect(relaunched.isPending)
        #expect(await relaunched.resume().isComplete)
        #expect(requests().last == "DELETE /watch/v1/bikes")
    }

    /// Runs a data wipe that erases anyway, with a step that erases the alerts' store, while the matcher answers each
    /// removal a minute late: the alerts' step passes its 30-second time limit during the first removal, and the wipe
    /// goes on without it and erases. Then the matcher answers that removal; this returns once the registrar has the
    /// answer, as `sink` shows, with the wipe's report.
    func eraseAnywayPastTheWithdrawalsTimeLimit(
        _ alerts: SavedSearchRelayAlerts,
        loggingTo sink: InMemoryLogSink
    ) async -> DataWipe.Report {
        var registry = Registry()
        alerts.register(into: &registry, timeLimit: .seconds(30))
        let store = store
        registry.add(DataWipe.Step("settings") { store.remove("listings-nostr.saved-search-alerts") })
        let wipeClock = ManualClock()
        let wipe = DataWipe(
            steps: registry.entries(of: DataWipe.Step.self),
            journal: InMemoryKeyValueStore(),
            clock: wipeClock
        )
        let sent = matcher.server.requests.count
        matcher.server.enqueue(.status(204).delayed(by: .seconds(60)))
        matcher.server.enqueue(.status(204).delayed(by: .seconds(60)))

        async let report = wipe.run(withdrawing: .skipFailed)
        await matcher.server.waitForRequests(count: sent + 1)
        await wipeClock.waitForSleepers(count: 1)
        wipeClock.advance(by: .seconds(30))
        let erased = await report
        await answerClock.waitForSleepers(count: 1)
        answerClock.advance(by: .seconds(60))
        let answered = await eventually { sink.entries.contains { $0.message.hasPrefix("Unregistered watch") } }
        #expect(answered, "The matcher's late answer reaches the registrar")
        return erased
    }

    @Test("A withdrawal left behind past its time limit stops: it sends no more removals and keeps nothing once erased")
    func aWithdrawalPastItsTimeLimitStops() async throws {
        let sink = InMemoryLogSink()
        let alerts = alerts(log: Log(category: "app", sink: sink, minimumLevel: .debug, now: { .distantPast }))
        await alerts.sync([Self.search("bikes"), Self.search("cars")])

        let report = await eraseAnywayPastTheWithdrawalsTimeLimit(alerts, loggingTo: sink)
        await settle()

        #expect(report.skippedWithdrawals.count == 1)
        #expect(requests(from: 2) == ["DELETE /watch/v1/bikes"])
        #expect(store.load("listings-nostr.saved-search-alerts") == nil)
    }
}
