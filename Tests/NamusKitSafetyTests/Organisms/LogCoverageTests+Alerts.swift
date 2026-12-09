import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - What the courier decides

extension LogCoverageTests {
    @Test func alertsLogWhenANewSOSDoesntWaitOutTheRetryAheadOfIt() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.kim], at: here)
        #expect(await eventually { sender.kinds(deliveredTo: .kim) == [.sos] })
        sender.fail(.kim, times: 1)
        sos.stop()
        // The all-clear fails, and waits 2 seconds to be tried again; a new SOS has it tried now, with the clock still.
        await clock.waitForSleepers(count: 1)
        try sos.start(alerting: [.kim])
        sos.skipCountdown()
        // Skipped, the new SOS goes before its search finds the location the source still holds, which then follows.
        #expect(await eventually {
            sender.kinds(deliveredTo: .kim) == [.sos, .allClear, .sos, .locationUpdate]
        })
        let newSOS = try #require(sender.alerts(deliveredTo: .kim).dropFirst(2).first)
        #expect(newSOS.location == nil)
        sos.stop()

        expectEntry(.warning, "safety.sos", "failure 1: FakeAlertSender.Failure.offline")
        expectEntry(.debug, "safety.sos", "now, without waiting")
        expectNothingPersonal()
    }

    @Test func alertsLogWhatTheyDropAfterAFailure() async throws {
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(locationUpdateInterval: .seconds(60), retry: .exact)))
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { sender.delivered.count == 1 })

        // An update goes to the sender, a newer one comes, and the first fails: the newer one replaces it.
        sender.hold()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        source.report(sampleLocation(at: clock.date, latitude: 48.86))
        #expect(await eventually { sender.heldCount == 1 })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        source.report(sampleLocation(at: clock.date, latitude: 48.87))
        #expect(await eventually { sos.state.incident?.lastLocationDate == clock.date })
        sender.fail(.sam, times: 1)
        sender.release()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.attempts.count == 3)
        sos.stop()

        expectEntry(.warning, "safety.sos", "Couldn't send locationUpdate")
        expectEntry(.debug, "safety.sos", "after the failure: newer ones replace it")
        expectNothingPersonal()
    }
}
