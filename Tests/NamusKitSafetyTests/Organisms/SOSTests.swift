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

extension Incident.Delivery.Status {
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

// MARK: - Failures and the all-clear

extension SOSTests {
    @Test func aFailedSendIsTriedAgainLaterEachTimeAndShows() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.fail(.sam, times: 2)
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam])

        let raised = clock.date
        #expect(await eventually {
            sos.state.incident?.deliveries == [
                delivery(.sam, .sos, .retrying(failures: 1, nextAttempt: raised.addingTimeInterval(2)))
            ]
        })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually {
            sos.state.incident?.deliveries == [
                delivery(.sam, .sos, .retrying(failures: 2, nextAttempt: raised.addingTimeInterval(6)))
            ]
        })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        #expect(await eventually { sos.state.incident?.deliveries.first?.status == .delivered(clock.date) })
        #expect(sos.state.incident?.deliveries.first?.reachedDate == clock.date)
        #expect(sender.attemptCount(for: .sam) == 3)
    }

    @Test func stoppingSendsTheAllClearInPlaceOfWhatHasntGone() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam, .ana])
        #expect(await eventually {
            guard let deliveries = sos.state.incident?.deliveries, deliveries.count == 2 else { return false }
            guard case .retrying = deliveries[1].status else { return false }
            return deliveries[0].status.isDelivered
        })

        sender.recover(.ana)
        sos.stop()
        guard case .ended(let ended) = sos.state else {
            Issue.record("Not ended: \(sos.state)")
            return
        }
        #expect(ended.endDate == clock.date)
        #expect(await eventually {
            sender.kinds(deliveredTo: .sam) == [.sos, .allClear] && sender.kinds(deliveredTo: .ana) == [.allClear]
        })
        #expect(await eventually {
            sos.state.incident?.deliveries.allSatisfy { $0.alert == .allClear && $0.status.isDelivered } == true
        })
        #expect(sos.state.incident?.deliveries.map(\.reachedDate) == [ended.startDate, nil])
        #expect(sender.alerts(deliveredTo: .ana)[0].incidentID == ended.id)

        sos.stop()
        sos.cancel()
        await settle()
        #expect(sender.delivered.count == 3)
    }

    @Test func stoppingDuringTheCountdownCancelsIt() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam])
        sos.stop()
        #expect(sos.state == .idle)
        clock.advance(by: .seconds(30))
        await settle()
        #expect(sender.attempts.isEmpty)
    }

    @Test func reachingNobodyFailsUntilItsTriedAgain() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.sam)
        let sos = makeSOS(SOS.Policy(
            locationUpdateInterval: nil,
            retry: SafetyAlert.RetryPolicy(initialDelay: .seconds(1), maximumAttempts: 2)
        ))
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually {
            guard case .retrying? = sos.state.incident?.deliveries.first?.status else { return false }
            return true
        })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))

        #expect(await eventually { sos.state.logName == "failed(notDelivered)" })
        guard case .failed(.notDelivered(let incident)) = sos.state else { return }
        #expect(incident.deliveries == [delivery(.sam, .sos, .failed(failures: 2))])
        #expect(sos.state.isOn)
        await settle()
        #expect(sender.attemptCount(for: .sam) == 2)

        sender.recover(.sam)
        sos.retry()
        #expect(await eventually { sos.state.incident?.deliveries.first?.status.isDelivered == true })
        guard case .active = sos.state else {
            Issue.record("Not active: \(sos.state)")
            return
        }
        sos.retry()
    }
}

// MARK: - The next launch, and a data wipe

extension SOSTests {
    @Test func anSOSThatsOnIsPickedUpAtTheNextLaunchAndCanBeStopped() async throws {
        locations.setInitialUpdates([.location(here)])
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam])
        #expect(await eventually { first?.state.incident?.deliveries.first?.status.isDelivered == true })
        let incident = try #require(first?.state.incident)
        first = nil

        locations.setInitialUpdates([])
        let second = makeSOS(store: store)
        #expect(second.state.incident?.id == incident.id)
        #expect(second.state.isOn)
        second.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
    }

    @Test func alertsStillOnTheirWayGoAgainAtTheNextLaunch() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        var first: SOS? = makeSOS(store: store)
        try await startAndCountDown(try #require(first), alerting: [.sam, .ana])
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] && sender.attemptCount(for: .ana) == 1 })
        first = nil

        locations.setInitialUpdates([])
        let relaunched = FakeAlertSender()
        let second = makeSOS(store: store, sender: relaunched)
        #expect(await eventually { relaunched.kinds(deliveredTo: .ana) == [.sos] })
        #expect(relaunched.kinds(deliveredTo: .sam).isEmpty)
        #expect(await eventually { second.state.incident?.deliveries.allSatisfy(\.status.isDelivered) == true })
    }

    @Test func somethingUnreadableKeptIsForgotten() {
        store.save(Data("not an SOS".utf8), to: "safety.sos")
        let sos = makeSOS(store: store)
        #expect(sos.state == .idle)
        #expect(store.load("safety.sos") == nil)
    }

    @Test func nothingIsKeptOnceTheAllClearHasGone() async throws {
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam])
        #expect(await eventually { store.load("safety.sos") != nil })
        sos.stop()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { store.load("safety.sos") == nil })
        #expect(makeSOS(store: store).state == .idle)
    }

    @Test func aDataWipeForgetsTheSOSWithoutSendingTheAllClear() async throws {
        locations.setInitialUpdates([.location(here)])
        sender.failAlways(.ana)
        let sos = makeSOS(store: store)
        try await startAndCountDown(sos, alerting: [.sam, .ana])
        #expect(await eventually { sender.delivered.count == 1 })

        var registry = Registry()
        sos.register(into: &registry)
        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
        #expect(report.isComplete)
        #expect(sos.state == .idle)
        #expect(store.load("safety.sos") == nil)

        sender.recover(.ana)
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.delivered.map(\.alert.kind) == [.sos])
        #expect(await eventually { locations.followerCount == 0 })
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
        locations.setInitialUpdates([.location(here)])
        let sos = makeSOS()
        sos.policy.countdown = .seconds(2)
        try sos.start(alerting: [.sam])
        #expect(sos.state == .countingDown(until: testStartDate.addingTimeInterval(2)))
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { sender.delivered.count == 1 })
    }
}
