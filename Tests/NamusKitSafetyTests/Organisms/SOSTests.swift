import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// The SOS counts down, goes to everyone with the location, keeps sending newer locations, tries again what fails,
/// ends with an all-clear, and picks up where it was at the next launch. Every wait runs on a clock the tests move, and
/// the location comes from NamusKitPlaces' locator over its scripted source.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SOSTests {
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let source = ScriptedLocationSource(authorization: LocationAuthorization(access: .granted(.whileInUse)))
    let store = InMemoryFileStore()

    func makeSOS(
        _ policy: SOS.Policy = .testing,
        store: (any FileStore)? = nil,
        sender: FakeAlertSender? = nil,
        source: ScriptedLocationSource? = nil,
        log: Log = .disabled
    ) -> SOS {
        let clock = clock
        return SOS(
            sender: sender ?? self.sender,
            locator: Locator(source: source ?? self.source, clock: clock, now: { clock.date }),
            policy: policy,
            store: store,
            clock: clock,
            now: { clock.date },
            log: log
        )
    }

    /// A location where the device is now.
    var here: Location {
        sampleLocation(at: clock.date)
    }

    /// Once a search for the location watches the source, reports `location`, if any, and waits until it's found.
    func find(_ location: Location?) async {
        await source.waitForLocationWatchers(count: 1)
        guard let location else { return }
        source.report(location)
        await source.waitForLocationWatchers(count: 0)
        await settle()
    }

    /// Starts `sos` for `recipients`, lets it find `location`, if any, and lets the countdown run out.
    func startAndCountDown(_ sos: SOS, alerting recipients: [Recipient], at location: Location? = nil) async throws {
        try sos.start(alerting: recipients)
        await find(location)
        // The countdown, and without a location, the search's time limit.
        await clock.waitForSleepers(count: location == nil ? 2 : 1)
        clock.advance(by: .seconds(5))
    }
}

extension SOS.Policy {
    /// The standard countdown, without location updates and with exact retries, so the only timers are the ones a test
    /// is about.
    static let testing = SOS.Policy(alerts: .testing)
}

// MARK: - Countdown

extension SOSTests {
    @Test func theSOSGoesToEveryoneWithTheLocationWhenTheCountdownEnds() async throws {
        let location = here
        let sos = makeSOS()

        try sos.start(alerting: [.sam, .ana])
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(5)))
        await find(location)
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attempts.isEmpty)
        clock.advance(by: .seconds(5))

        #expect(await eventually { sos.state.incident?.deliveries.allSatisfy(\.status.isAccepted) == true })
        let alerts = sender.delivered.map(\.alert)
        #expect(alerts.count == 2)
        #expect(Set(alerts.map(\.id)).count == 1)
        #expect(alerts.allSatisfy { $0.kind == .sos && $0.location == location && $0.date == clock.date })
        guard case .active(let incident) = sos.state else {
            Issue.record("Not active: \(sos.state)")
            return
        }
        #expect(incident.id == alerts[0].incidentID)
        #expect(incident.kind == .sos)
        #expect(incident.startDate == clock.date)
        #expect(incident.lastLocationDate == clock.date)
        #expect(incident.deliveries == [
            delivery(.sam, .sos, .accepted(clock.date), accepted: clock.date),
            delivery(.ana, .sos, .accepted(clock.date), accepted: clock.date)
        ])
    }

    @Test func cancellingTheCountdownSendsNothingAndStopsLookingForTheLocation() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)

        sos.cancel()
        #expect(sos.state == .idle)
        await source.waitForLocationWatchers(count: 0)
        clock.advance(by: .seconds(60))
        await settle()
        #expect(sender.attempts.isEmpty)
    }

    @Test func startingAgainWhileOnRaisesOneSOS() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        try sos.start(alerting: [.sam, .ana])
        await find(here)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))

        #expect(await eventually { sender.delivered.count == 1 })
        try sos.start(alerting: [.ana])
        await settle()
        #expect(sender.attempts.map(\.recipient) == [.sam])
        #expect(source.locationWatcherCount == 0)
    }

    @Test func withNoOneToAlertItFailsAndSaysWhy() async throws {
        let sos = makeSOS()
        #expect(throws: SafetyError.noRecipients) { try sos.start(alerting: []) }
        #expect(sos.state == .failed(.noRecipients))
        await settle()
        #expect(source.locationWatcherCount == 0)

        // Choosing someone then works, and a repeat counts once.
        try sos.start(alerting: [.sam, .sam])
        await find(here)
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        await settle()
        #expect(sender.attempts.count == 1)
    }

    @Test func skippingTheCountdownSendsTheSOSAtOnceWithTheLocationFound() async throws {
        let location = here
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        await find(location)
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == location)
        sos.skipCountdown()
        sos.cancel()
        #expect(sos.state.isOngoing)
    }

    @Test func skippingSendsWithoutWaitingForALocationAndOneFollows() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)

        let location = here
        source.report(location)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == location)
    }

    @Test func skippingOnceTheCountdownEndedStopsTheWaitForALocation() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        // It waits, as the search does, until 10 seconds from the start.
        await clock.waitForSleepers(count: 2)
        await settle()
        #expect(sender.attempts.isEmpty)

        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
    }

    @Test func aCountdownOfZeroSendsAtOnce() async throws {
        let location = here
        source.report(location)
        let sos = makeSOS(SOS.Policy(countdown: .zero, alerts: .testing))
        try sos.start(alerting: [.sam])
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == location)
    }
}

// MARK: - Location

extension SOSTests {
    @Test func withoutALocationItWaitsUntilTheTimeLimitAndOneFoundLaterFollows() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 2)
        await settle()
        #expect(sender.attempts.isEmpty)
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(5)))

        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
        #expect(sos.state.incident?.lastLocationDate == nil)

        // It looks again 10 seconds later, and finds where the device is by then.
        let late = here
        source.report(late)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        let update = sender.alerts(deliveredTo: .sam)[1]
        #expect(update.location == late)
        #expect(update.incidentID == sender.delivered[0].alert.incidentID)
        #expect(await eventually { sos.state.incident?.lastLocationDate == clock.date })
    }

    @Test func aLocationFoundWhileItWaitsSendsTheSOSAtOnce() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 2)

        clock.advance(by: .seconds(2))
        let location = here
        source.report(location)
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == location)
        await settle()
        #expect(sender.delivered.count == 1)
    }

    @Test func withLocationNotAllowedItGoesWithoutWaiting() async throws {
        let denied = ScriptedLocationSource(authorization: LocationAuthorization(access: .denied))
        let sos = makeSOS(source: denied)
        try sos.start(alerting: [.sam])
        await clock.waitForSleepers(count: 1)
        await settle()
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
        #expect(denied.authorizationRequests.isEmpty)
    }

    @Test func whenTheSourceStopsGivingLocationsItGoesWithoutWaitingAndLooksAgainSoon() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        await source.waitForLocationWatchers(count: 1)
        source.finishLocationUpdates()
        await source.waitForLocationWatchers(count: 0)
        await settle()
        // The countdown, and the next search, 10 seconds after the one that failed.
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)

        // The search it set before the SOS went finds where the person is, within the location's time limit.
        let location = here
        source.report(location)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == location)
    }

    @Test func anOldLocationIsLeftOutAndAFreshOneFollows() async throws {
        source.report(sampleLocation(at: testStartDate.addingTimeInterval(-600)))
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)

        let fresh = here
        source.report(fresh)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == fresh)
    }

    @Test func newerLocationsFollowEveryIntervalWhileItsOn() async throws {
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(locationUpdateInterval: .seconds(60), retry: .exact)))
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually { sender.delivered.count == 1 })

        // The next search is a minute after the SOS went; the device has moved by then.
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        let newer = sampleLocation(at: clock.date, latitude: 48.86)
        source.report(newer)
        clock.advance(by: .seconds(30))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == newer)

        // Nothing newer a minute later: the search finds nothing fresh, and no update goes.
        await source.waitForLocationWatchers(count: 0)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        await source.waitForLocationWatchers(count: 1)
        await clock.waitForSleepers(count: 2)
        clock.advance(by: .seconds(10))
        await source.waitForLocationWatchers(count: 0)
        await settle()
        #expect(sender.delivered.count == 2)

        // Once it ends, no more searches or updates.
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam).last == .allClear })
        clock.advance(by: .seconds(600))
        source.report(sampleLocation(at: clock.date))
        await settle()
        #expect(sender.delivered.count == 3)
        #expect(source.locationWatcherCount == 0)
    }
}

// MARK: - Watching

extension SOSTests {
    @Test func updatesStartWithThePresentStateAndFollowEachChange() async throws {
        let sos = makeSOS()
        var states = sos.updates().makeAsyncIterator()
        #expect(await states.next() == .idle)

        try sos.start(alerting: [.sam])
        #expect(await states.next() == .countingDown(until: testStartDate.addingTimeInterval(5)))
        sos.cancel()
        #expect(await states.next() == .idle)
    }

    @Test func aPolicyChangeAppliesFromTheNextStart() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        sos.policy.countdown = .seconds(2)
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(5)))
        await find(here)
        await clock.waitForSleepers(count: 1)

        // The SOS counting down keeps the countdown it started with.
        clock.advance(by: .seconds(2))
        await settle()
        #expect(sender.attempts.isEmpty)
        clock.advance(by: .seconds(3))
        #expect(await eventually { sender.delivered.count == 1 })

        // The next one counts down for the new time.
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        try sos.start(alerting: [.sam])
        #expect(sos.state == .countingDown(until: clock.date.addingTimeInterval(2)))
    }

    @Test func aCountdownWhoseWaitEndsAsItsCancelledNeverRaisesTheNextOne() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        await find(here)
        await clock.waitForSleepers(count: 1)

        // The countdown's wait ends, and before it can act, the person cancels and starts again.
        clock.advance(by: .seconds(5))
        sos.cancel()
        try sos.start(alerting: [.ana])
        let restarted = clock.date
        await settle()
        #expect(sos.state == .countingDown(until: restarted.addingTimeInterval(5)))
        #expect(sender.attempts.isEmpty)

        // The new one counts down its whole time.
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.map(\.recipient) == [.ana] })
    }
}
