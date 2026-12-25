import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitTesting
import Testing

/// What the saved-search alerts log, under "listings-nostr.alerts": counts and outcomes, never a search's name, area,
/// category, prices or identifier, nor a watch's pass.
///
/// The alerts run on their own suite's stub matcher and manual clock, built as that suite builds them.
extension LogCoverageTests {
    /// The alerts' category.
    static let alerts = "listings-nostr.alerts"

    /// An entry the alerts wrote.
    func alertsWrote(_ level: LogLevel, _ message: String) -> Written {
        Written(level, message, category: Self.alerts)
    }

    @Test func theAlertsWriteCountsUnderTheirOwnCategory() async throws {
        let rig = SavedSearchRelayAlertsTests()
        let alerts = rig.alerts(log: log)

        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes"), SavedSearchRelayAlertsTests.search("cars")])
        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes", alerts: .daily)])
        await alerts.sync([
            SavedSearchRelayAlertsTests.search("bikes", alerts: .daily),
            SavedSearchRelayAlertsTests.search("anywhere", area: nil)
        ])

        #expect(Set(sink.entries.map(\.category)).isSubset(of: [
            Self.alerts, "places-nostr.watches", "api", "api.signing", "api.redirects"
        ]))
        #expect(written(under: Self.alerts) == [
            alertsWrote(.info, "Registered 2 watch(es), 0 of them again, and unregistered 0"),
            alertsWrote(.info, "Registered 1 watch(es), 1 of them again, and unregistered 1"),
            alertsWrote(.debug, "Left out 1 saved search(es) that read everywhere, which no matcher watches")
        ])
        withExtendedLifetime(alerts) {}
    }

    @Test func aFailedRequestIsLoggedWithItsErrorAndWhenItGoesAgain() async throws {
        let rig = SavedSearchRelayAlertsTests()
        rig.matcher.setDown(true)
        let alerts = rig.alerts(policy: SavedSearchRelayAlertsTests.retrying(after: 60), log: log)

        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes")])

        #expect(written(under: Self.alerts) == [alertsWrote(
            .warning, "A request to the matcher failed: AreaPostError.unavailable; it's tried again in 60.0 seconds"
        )])
        withExtendedLifetime(alerts) {}
    }

    @Test func aPassTheAppCantGiveIsLogged() async throws {
        let rig = SavedSearchRelayAlertsTests()
        await rig.alerts().sync([SavedSearchRelayAlertsTests.search("bikes")])
        let relaunched = rig.alerts(policy: SavedSearchRelayAlertsTests.retrying(after: 60), log: log) { _ in
            throw CancellationError()
        }

        await relaunched.sync([SavedSearchRelayAlertsTests.search("bikes"), SavedSearchRelayAlertsTests.search("cars")])

        #expect(written(under: Self.alerts) == [
            alertsWrote(.debug, "The app gave no pass, so a watch is kept as it is: CancellationError"),
            alertsWrote(
                .warning,
                "The app gave no pass for a watch that's due: CancellationError; it's tried again in 60.0 seconds"
            )
        ])
        withExtendedLifetime(relaunched) {}
    }

    @Test func unreadableRegistrationsAreLogged() async throws {
        let rig = SavedSearchRelayAlertsTests()
        rig.store.save(Data("not the registrations".utf8), to: "listings-nostr.saved-search-alerts")
        let alerts = rig.alerts(log: log)

        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes")])

        #expect(written(under: Self.alerts) == [
            // The decoder's error, as Foundation's domain and code, with the reader's beneath it.
            alertsWrote(.warning, """
                The kept registrations can't be read, so each watch is registered afresh: \
                NSCocoaErrorDomain 4864 ← NSCocoaErrorDomain 3840
                """),
            alertsWrote(.info, "Registered 1 watch(es), 0 of them again, and unregistered 0")
        ])
        withExtendedLifetime(alerts) {}
    }

    @Test func aWithdrawalIsLoggedAsACount() async throws {
        let rig = SavedSearchRelayAlertsTests()
        let alerts = rig.alerts(log: log)
        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes"), SavedSearchRelayAlertsTests.search("cars")])

        _ = await rig.wipe(of: alerts).run()

        #expect(written(under: Self.alerts).suffix(2) == [
            alertsWrote(.debug, "Withdrawing the watches"),
            alertsWrote(.info, "Withdrew 2 watch(es)")
        ])
    }

    @Test func aWithdrawalTheMatcherRefusesIsLoggedAsAnError() async throws {
        let rig = SavedSearchRelayAlertsTests()
        let alerts = rig.alerts(log: log)
        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes"), SavedSearchRelayAlertsTests.search("cars")])
        rig.matcher.setDown(true)

        _ = await rig.wipe(of: alerts).run()

        #expect(written(under: Self.alerts).suffix(2) == [
            alertsWrote(.debug, "Withdrawing the watches"),
            alertsWrote(.error, "Couldn't withdraw 2 of 2 watch(es): AreaPostError.unavailable")
        ])
    }

    @Test func aWithdrawalStoppedPastItsTimeLimitIsLoggedWithHowManyAreLeft() async throws {
        let rig = SavedSearchRelayAlertsTests()
        let alerts = rig.alerts(log: log)
        await alerts.sync([SavedSearchRelayAlertsTests.search("bikes"), SavedSearchRelayAlertsTests.search("cars")])

        _ = await rig.eraseAnywayPastTheWithdrawalsTimeLimit(alerts, loggingTo: sink)

        let stopped = alertsWrote(.warning, "Stopped withdrawing the watches when cancelled, with 1 of 2 left")
        #expect(await eventually { written(under: Self.alerts).last == stopped })
    }

    @Test("A sync while the watches are being withdrawn is left out, and the log says so")
    func aSyncDuringAWithdrawalIsLeftOut() async throws {
        let rig = SavedSearchRelayAlertsTests()
        let passes = HeldPasses()
        let alerts = rig.alerts(log: log) { _ in await passes.pass() }
        async let synced: Void = alerts.sync([SavedSearchRelayAlertsTests.search("bikes")])
        #expect(await eventually { passes.asks == 1 })
        let wipe = rig.wipe(of: alerts)
        async let report = wipe.run()
        let withdrawing = alertsWrote(.debug, "Withdrawing the watches")
        #expect(await eventually { written(under: Self.alerts).contains(withdrawing) })

        await alerts.sync([SavedSearchRelayAlertsTests.search("cars")])
        passes.open()
        await synced

        #expect(await report.isComplete)
        #expect(rig.requests() == ["PUT /watch/v1/bikes", "DELETE /watch/v1/bikes"])
        #expect(written(under: Self.alerts) == [
            withdrawing,
            alertsWrote(.notice, "Didn't sync: the watches are withdrawn for a data wipe"),
            alertsWrote(.info, "Registered 1 watch(es), 0 of them again, and unregistered 0"),
            alertsWrote(.info, "Withdrew 1 watch(es)")
        ])
    }

    @Test func theAlertsLogShowsNoSearchOrPass() async throws {
        let rig = SavedSearchRelayAlertsTests()
        rig.store.save(Data("not the registrations".utf8), to: "listings-nostr.saved-search-alerts")
        let alerts = rig.alerts(policy: SavedSearchRelayAlertsTests.retrying(after: 60), log: log)
        let priced = SavedSearchRelayAlertsTests.search("bikes", price: .init(lower: 100, upper: 600))
        let nearby = SavedSearchRelayAlertsTests.search("cars", area: .around(Samples.square, radius: .kilometers(2)))
        await alerts.sync([priced, nearby, SavedSearchRelayAlertsTests.search("anywhere", area: nil)])
        rig.matcher.setDown(true)
        await alerts.sync([priced])
        _ = await rig.wipe(of: alerts).run()

        let entries = sink.entries
        #expect(entries.count >= 6)
        let hidden = [
            "bikes", "cars", "anywhere", "Bicycles", "bicycles", "square", "u281", "48.13", "11.57", "price", "EUR",
            "+/8AAQ==", SavedSearchRelayAlertsTests.watchKey.publicKey.hexEncodedString()
        ]
        for entry in entries {
            for text in hidden {
                #expect(!entry.message.contains(text), "\(entry.category): \(entry.message)")
            }
        }
    }
}
