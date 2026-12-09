import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitPlaces

// What a share logs: its updates, what it holds back, why it didn't start and why it ended.
extension LogCoverageTests {
    @Test func aShareLogsItsUpdatesWhatItHoldsBackAndItsEnd() async throws {
        let harness = ShareHarness(log: log)
        try await driveThroughALife(harness)

        let category = "places.sharing"
        expectEntry(.info, category, "Starting a share for 3600.0 seconds at exact precision")
        expectEntry(.debug, category, "The share is starting")
        expectEntry(.debug, category, "The share is sharing")
        expectEntry(.debug, category, "Sent update 0: first")
        expectEntry(.debug, category, "Holding a move until the minimum interval has passed")
        expectEntry(.debug, category, "Sent update 1: held move")
        expectEntry(.debug, category, "Left out a location that hadn't moved far enough")
        expectEntry(.debug, category, "Left out a location older than the maximum age")
        expectEntry(.warning, category, "Couldn't send update 2, the move: RecordingSender.Failure.offline")
        expectEntry(.debug, category, "Sent update 3: heartbeat")
        expectEntry(.notice, category, "Location permission changed to whileInUse, reduced")
        expectEntry(.debug, category, "The location is unavailable for now")
        expectEntry(.info, category, "Ended the share: stopped; the end is update 4")
        expectEntry(.debug, category, "The share is ended (stopped)")
        expectEntry(.error, category, "Couldn't send update 4, the end: RecordingSender.Failure.offline")
        expectEntry(.debug, category, "Didn't stop the share: it has ended")
        expectEntry(.warning, category, "Didn't start the share: it's ended (stopped)")
        expectNothingPersonal()
    }

    @Test func aShareLogsWhyItDidntStart() async throws {
        let category = "places.sharing"

        let denied = ShareHarness(authorization: LocationAuthorization(access: .denied), log: log)
        await #expect(throws: PlacesError.notAuthorized(.denied)) { try await denied.share.start() }
        expectEntry(.warning, category, "Couldn't start the share: permission is denied")

        let asking = ShareHarness(authorization: .notDetermined, log: log)
        try await asking.start()
        expectEntry(.info, category, "Asking for location permission whileInUse")
        expectEntry(.notice, category, "Location permission after asking: whileInUse")

        let timingOut = ShareHarness(log: log)
        let starting = Task { try await timingOut.share.start() }
        await timingOut.source.waitForLocationWatchers(count: 1)
        await timingOut.clock.waitForSleepers(count: 1)
        timingOut.clock.advance(by: .seconds(15))
        await #expect(throws: PlacesError.locationUnavailable) { try await starting.value }
        expectEntry(.error, category, "Couldn't start the share: no recent location within 15.0 seconds")

        let stopping = ShareHarness(log: log)
        let stopped = Task { try await stopping.share.start() }
        await stopping.source.waitForLocationWatchers(count: 1)
        await stopping.share.stop()
        await #expect(throws: PlacesError.cancelled) { try await stopped.value }
        expectEntry(.info, category, "Stopped the share while it was starting")

        let cancelling = ShareHarness(log: log)
        let cancelled = Task { try await cancelling.share.start() }
        await cancelling.source.waitForLocationWatchers(count: 1)
        cancelled.cancel()
        await #expect(throws: PlacesError.cancelled) { try await cancelled.value }
        expectEntry(.info, category, "The start was cancelled")

        await ShareHarness(log: log).share.stop()
        expectEntry(.info, category, "Stopped a share that hadn't started")
        expectNothingPersonal()
    }

    @Test func aShareLogsWhyItEnded() async throws {
        let category = "places.sharing"

        let clock = ManualClock(startDate: testStartDate)
        let late = LocationShare(
            until: testStartDate,
            source: ScriptedLocationSource(),
            sender: RecordingSender(),
            clock: clock,
            now: { clock.date },
            log: log
        )
        try await late.start()
        expectEntry(.notice, category, "The share's end date has passed: sending only its end")
        expectEntry(.info, category, "Ended the share: expired; the end is update 0")

        let ending = ShareHarness(log: log)
        try await ending.start()
        ending.source.finishLocationUpdates()
        await ending.sender.waitForUpdates(count: 2)
        expectEntry(.warning, category, "The system stopped giving locations")
        expectEntry(.info, category, "Ended the share: locationUnavailable; the end is update 1")

        let revoking = ShareHarness(log: log)
        try await revoking.start()
        revoking.source.setAuthorization(LocationAuthorization(access: .restricted))
        await revoking.sender.waitForUpdates(count: 2)
        expectEntry(.notice, category, "Location permission changed to restricted")
        expectEntry(.info, category, "Ended the share: authorizationRevoked; the end is update 1")

        expectNothingPersonal()
    }

    /// Starts a share, holds a move, leaves out a small move and an old location, fails a move, sends a heartbeat,
    /// sees permission change, and stops it with its end failing.
    func driveThroughALife(_ harness: ShareHarness) async throws {
        try await harness.start()
        await harness.advance(by: .seconds(10))
        harness.source.report(harness.here(north: 100))
        harness.source.report(harness.here(north: 101))
        await harness.source.waitUntilHandled()
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(20))
        await harness.sender.waitForUpdates(count: 2)

        await harness.advance(by: .seconds(31))
        harness.source.report(harness.here(north: 105))
        harness.source.report(location(Places.station, at: testStartDate.addingTimeInterval(-100)))
        harness.sender.isFailing = true
        harness.source.report(harness.here(north: 300))
        await harness.sender.waitForUpdates(count: 3)
        harness.sender.isFailing = false

        await harness.source.waitUntilHandled()
        await harness.clock.waitForSleepers(count: 2)
        harness.clock.advance(by: .seconds(300))
        await harness.sender.waitForUpdates(count: 4)

        harness.source.setAuthorization(LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced))
        harness.source.reportUnavailable()
        await harness.source.waitUntilHandled()
        harness.sender.isFailing = true
        await harness.share.stop()
        await harness.share.stop()
        await #expect(throws: PlacesError.alreadyStarted) { try await harness.share.start() }
    }
}
