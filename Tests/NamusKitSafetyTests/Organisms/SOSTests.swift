import Foundation
import NamusKitCore
import NamusKitPlaces
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// The SOS counts down, goes to everyone with the location, keeps sending newer locations, tries again what fails,
/// ends with an all-clear, and picks up where it was at the next launch. Every wait runs on a clock the tests move.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SOSTests {
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let locations = FakeLocationSource()
    let store = InMemoryKeyValueStore()

    func makeSOS(
        _ policy: SOS.Policy = .testing,
        store: (any KeyValueStore)? = nil,
        sender: FakeAlertSender? = nil,
        log: Log = .disabled
    ) -> SOS {
        let clock = clock
        return SOS(
            sender: sender ?? self.sender,
            locations: locations,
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

    /// Starts `sos` for `recipients`, lets it take in what the location source has, and lets the countdown run out.
    func startAndCountDown(_ sos: SOS, alerting recipients: [Recipient]) async throws {
        try sos.start(alerting: recipients)
        await clock.waitForSleepers(count: 1)
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        clock.advance(by: .seconds(5))
    }
}

extension SOS.Policy {
    /// The standard policy without location updates, so the only timers are the ones a test is about.
    static let testing = SOS.Policy(locationUpdateInterval: nil)
}

extension Incident.DeliveryStatus {
    /// Whether it's delivered.
    var isDelivered: Bool {
        if case .delivered = self { true } else { false }
    }
}

// MARK: - Countdown

extension SOSTests {
    @Test func theSOSGoesToEveryoneWithTheLocationWhenTheCountdownEnds() async throws {
        let location = here
        locations.setInitialUpdates([.location(location)])
        let sos = makeSOS()

        try sos.start(alerting: [.sam, .ana])
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(5)))
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attempts.isEmpty)
        clock.advance(by: .seconds(5))

        #expect(await eventually { sos.state.incident?.deliveries.allSatisfy(\.status.isDelivered) == true })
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
            delivery(.sam, .sos, .delivered(clock.date), reached: clock.date),
            delivery(.ana, .sos, .delivered(clock.date), reached: clock.date)
        ])
    }

    @Test func cancellingTheCountdownSendsNothingAndStopsFollowingTheLocation() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        #expect(await eventually { locations.followerCount == 1 })

        sos.cancel()
        #expect(sos.state == .idle)
        clock.advance(by: .seconds(60))
        await settle()
        #expect(sender.attempts.isEmpty)
        #expect(await eventually { locations.followerCount == 0 })
    }

    @Test func startingAgainWhileOnRaisesOneSOS() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        try sos.start(alerting: [.sam, .ana])
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))

        #expect(await eventually { sender.delivered.count == 1 })
        try sos.start(alerting: [.ana])
        await settle()
        #expect(sender.attempts.map(\.recipient) == [.sam])
        #expect(locations.openedCount == 1)
    }

    @Test func withNoOneToAlertItFailsAndSaysWhy() async throws {
        let sos = makeSOS()
        #expect(throws: SafetyError.noRecipients) { try sos.start(alerting: []) }
        #expect(sos.state == .failed(.noRecipients))
        #expect(locations.openedCount == 0)

        // Choosing someone then works, and a repeat counts once.
        locations.setInitialUpdates([.location(here)])
        try sos.start(alerting: [.sam, .sam])
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        await settle()
        #expect(sender.attempts.count == 1)
    }

    @Test func skippingTheCountdownSendsTheSOSAtOnceWithTheLocationItHas() async throws {
        let location = here
        locations.setInitialUpdates([.location(location)])
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        #expect(await eventually { locations.followerCount == 1 })
        await settle()
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == location)
        sos.skipCountdown()
        sos.cancel()
        #expect(sos.state.isOn)
    }

    @Test func skippingSendsWithoutWaitingForALocationAndOneFollows() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)

        let location = here
        #expect(await eventually { locations.followerCount == 1 })
        locations.send(.location(location))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == location)
    }

    @Test func skippingOnceTheCountdownEndedStopsTheWaitForALocation() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attempts.isEmpty)

        sos.skipCountdown()
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
    }

    @Test func aCountdownOfZeroSendsAtOnce() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS(SOS.Policy(countdown: .zero, locationUpdateInterval: nil))
        try sos.start(alerting: [.sam])
        #expect(await eventually { sender.delivered.count == 1 })
    }
}

// MARK: - Location

extension SOSTests {
    @Test func withoutALocationItWaitsUntilTheTimeLimitAndALateOneFollows() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        // The countdown is over; it waits up to 10 seconds from the start for a location.
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attempts.isEmpty)
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(5)))

        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
        #expect(sos.state.incident?.lastLocationDate == nil)

        let late = here
        locations.send(.location(late))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        let update = sender.alerts(deliveredTo: .sam)[1]
        #expect(update.location == late)
        #expect(update.incidentID == sender.delivered[0].alert.incidentID)
        #expect(await eventually { sos.state.incident?.lastLocationDate == clock.date })
    }

    @Test func aLocationThatComesWhileItWaitsSendsTheSOSAtOnce() async throws {
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 1)

        clock.advance(by: .seconds(2))
        let location = here
        locations.send(.location(location))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == location)
        await settle()
        #expect(sender.delivered.count == 1)
    }

    @Test func withLocationNotAllowedItGoesWithoutWaiting() async throws {
        locations.setInitialUpdates([.permissionChanged(LocationPermission(access: .denied))])
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == nil)
    }

    @Test func whenTheSourceStopsGivingLocationsItGoesWithoutWaiting() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        #expect(await eventually { locations.followerCount == 1 })
        locations.finishAll()
        await settle()
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
    }

    @Test func anOldLocationGoesOnlyWhenNoFreshOneComesAndAFreshOneFollows() async throws {
        let old = sampleLocation(at: testStartDate.addingTimeInterval(-600))
        locations.setInitialUpdates([.location(old)])
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attempts.isEmpty)

        clock.advance(by: .seconds(5))
        #expect(await eventually { sender.delivered.count == 1 })
        #expect(sender.delivered[0].alert.location == old)

        let fresh = here
        locations.send(.location(fresh))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == fresh)
    }

    @Test func newerLocationsFollowEveryIntervalWhileItsOn() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS(SOS.Policy(locationUpdateInterval: .seconds(60)))
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually { sender.delivered.count == 1 })

        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(30))
        let newer = sampleLocation(at: clock.date, latitude: 48.86)
        locations.send(.location(newer))
        await settle()
        clock.advance(by: .seconds(30))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(sender.alerts(deliveredTo: .sam)[1].location == newer)

        // Nothing newer: no update.
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        await settle()
        #expect(sender.delivered.count == 2)

        // Once it ends, no more updates.
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam).last == .allClear })
        clock.advance(by: .seconds(600))
        locations.send(.location(sampleLocation(at: clock.date)))
        await settle()
        #expect(sender.delivered.count == 3)
    }
}
