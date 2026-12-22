import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// The courier sends each recipient's alerts one at a time and in order, everyone at once, reports every step, takes
/// out what a newer alert makes out of date unless it's being sent, and doesn't let a new emergency wait out a retry.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AlertCourierTests {
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let incident = UUID()

    func makeCourier(
        retry: SafetyAlert.RetryPolicy = .exact,
        queue: AlertQueue = AlertQueue(),
        randomUnit: @escaping @Sendable () -> Double = { 0 }
    ) -> AlertCourier {
        let clock = clock
        return AlertCourier(
            queue: queue,
            sender: sender,
            retry: retry,
            stopwatch: Stopwatch(clock),
            now: { clock.date },
            randomUnit: randomUnit,
            log: .disabled
        )
    }

    func alert(_ kind: SafetyAlert.Kind, incident: UUID? = nil) -> SafetyAlert {
        SafetyAlert(incidentID: incident ?? self.incident, kind: kind, date: clock.date)
    }

    @Test func eachRecipientsAlertsGoOneAtATimeInOrder() async {
        let courier = makeCourier()
        var reports: [AlertCourier.Report] = []
        courier.onReport = { reports.append($0) }
        sender.hold()

        let sos = alert(.sos)
        courier.send(sos, to: [.sam, .ana])
        #expect(await eventually { sender.heldCount == 2 })
        let update = alert(.locationUpdate)
        courier.send(update, to: [.sam])
        await settle()
        #expect(sender.attempts.count == 2)

        sender.release()
        #expect(await eventually { sender.delivered.count == 3 })
        #expect(sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate])
        #expect(await eventually { courier.isIdle })
        let samSteps = reports.filter { $0.recipient == .sam }.map { "\($0.alert.kind.rawValue) \($0.status.logName)" }
        #expect(samSteps == [
            "sos waiting", "sos sending", "sos accepted", "locationUpdate sending", "locationUpdate accepted"
        ])
    }

    @Test func aNewerUpdateTakesThePlaceOfOneWaitingButNotOfOneBeingSent() async {
        let courier = makeCourier()
        sender.hold()
        courier.send(alert(.locationUpdate), to: [.sam])
        #expect(await eventually { sender.heldCount == 1 })
        courier.send(alert(.locationUpdate), to: [.sam])
        let newest = alert(.locationUpdate)
        courier.send(newest, to: [.sam])

        sender.release()
        #expect(await eventually { sender.delivered.count == 2 })
        await settle()
        #expect(sender.attempts.count == 2)
        #expect(sender.delivered.last?.alert == newest)
    }

    @Test func anUpdateWaitingToBeTriedAgainGivesWayToANewerOneAtOnce() async {
        let courier = makeCourier()
        sender.fail(.sam, times: 1)
        courier.send(alert(.locationUpdate), to: [.sam])
        await clock.waitForSleepers(count: 1)

        let newer = alert(.locationUpdate)
        courier.send(newer, to: [.sam])
        #expect(await eventually { sender.delivered.map(\.alert) == [newer] })
        #expect(await eventually { courier.isIdle })
    }

    @Test func theAllClearWaitsBehindTheSOSItEnds() async {
        let courier = makeCourier()
        sender.fail(.sam, times: 1)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)

        courier.send(alert(.locationUpdate), to: [.sam])
        courier.send(alert(.allClear), to: [.sam])
        #expect(courier.queue.count == 2)
        clock.advance(by: .seconds(2))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
    }

    @Test func aNewIncidentsFirstAlertDoesntWaitOutTheRetryAheadOfIt() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(60)))
        sender.fail(.sam, times: 1)
        courier.send(alert(.allClear, incident: UUID()), to: [.sam])
        await clock.waitForSleepers(count: 1)

        // An all-clear from an earlier SOS waits a minute to be tried again; a new SOS goes now, and the all-clear
        // after its own wait.
        courier.send(alert(.sos), to: [.sam])
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
        #expect(await eventually { courier.isIdle })
    }

    @Test func aNewIncidentsFirstAlertQueuedWhileTheOneAheadIsBeingSentGoesWhenThatOneFails() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(60)))
        sender.hold()
        courier.send(alert(.allClear, incident: UUID()), to: [.sam])
        #expect(await eventually { sender.heldCount == 1 })
        courier.send(alert(.sos), to: [.sam])

        // The all-clear fails and waits a minute; the SOS doesn't wait with it.
        sender.fail(.sam, times: 1)
        sender.release()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(60))
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })
    }

    @Test func aNewIncidentsFirstAlertGoesWhileAnEarlierOneKeepsFailing() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(60)))
        let earlier = UUID()
        var statuses: [UUID: Incident.DeliveryStatus] = [:]
        courier.onReport = { statuses[$0.alert.incidentID] = $0.status }
        sender.failAlways(incident: earlier)
        courier.send(alert(.sos, incident: earlier), to: [.sam])
        await clock.waitForSleepers(count: 1)

        // The sender refuses the earlier SOS every time; the new one goes now, and the earlier one keeps its own wait.
        courier.send(alert(.sos), to: [.sam])
        #expect(await eventually { statuses[incident] == .accepted(clock.date) })
        #expect(sender.alerts(deliveredTo: .sam).map(\.incidentID) == [incident])
        #expect(statuses[earlier] == .retrying(failures: 1, nextAttempt: testStartDate.addingTimeInterval(60)))
        #expect(sender.attempts.filter { $0.alert.incidentID == earlier }.count == 1)
    }

    @Test func anAlertThatFailsAfterANewerOneCameIsDroppedForIt() async {
        let courier = makeCourier()
        sender.hold()
        let older = alert(.locationUpdate)
        courier.send(older, to: [.sam])
        #expect(await eventually { sender.heldCount == 1 })
        let newer = alert(.locationUpdate)
        courier.send(newer, to: [.sam])

        // The older update was kept while it was with the sender; once it fails, the newer one goes in its place.
        sender.fail(.sam, times: 1)
        sender.release()
        #expect(await eventually { sender.delivered.map(\.alert) == [newer] })
        await settle()
        #expect(sender.attempts.map(\.alert) == [older, newer])
        #expect(clock.sleeperCount == 0)
    }

    @Test func anAlertGivenUpOnMakesWayForANewIncidentBehindIt() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(2), maximumAttempts: 1))
        sender.hold()
        let earlier = UUID()
        courier.send(alert(.sos, incident: earlier), to: [.sam])
        #expect(await eventually { sender.heldCount == 1 })
        courier.send(alert(.allClear, incident: earlier), to: [.sam])
        courier.send(alert(.sos), to: [.sam])

        // The earlier SOS fails for the last time: neither it nor its all-clear holds the new SOS back.
        sender.fail(.sam, times: 1)
        sender.release()
        #expect(await eventually { sender.delivered.map(\.alert.incidentID) == [incident] })
        #expect(await eventually { courier.isIdle })
        #expect(sender.kinds(deliveredTo: .sam) == [.sos])
    }

    @Test func givingUpStopsTheLineUntilItsTriedAgain() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(2), maximumAttempts: 1))
        var statuses: [Incident.DeliveryStatus] = []
        courier.onReport = { statuses.append($0.status) }
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        #expect(await eventually { statuses.last == .failed(failures: 1) })

        courier.send(alert(.locationUpdate), to: [.sam])
        await settle()
        #expect(sender.attempts.count == 1)

        sender.recover(.sam)
        #expect(courier.retryNow() == 1)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(await eventually { courier.isIdle })
        #expect(courier.retryNow() == 0)
    }

    @Test func tryingAgainNowWakesALineWaitingToBeTriedAgain() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(60)))
        sender.fail(.sam, times: 1)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)

        #expect(courier.retryNow() == 1)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
    }

    @Test func tryingAgainNowLeavesAnAlertBeingTriedAgainAsItIs() async {
        let courier = makeCourier(retry: .exactly(from: .seconds(60)))
        var reports: [AlertCourier.Report] = []
        courier.onReport = { reports.append($0) }
        sender.fail(.sam, times: 1)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)
        sender.hold()
        clock.advance(by: .seconds(60))
        #expect(await eventually { sender.heldCount == 1 })
        reports = []

        // The SOS is with the sender for its second try: it's being sent, not waiting.
        #expect(courier.retryNow() == 0)
        #expect(reports.isEmpty)
        // The try under way ends as any does.
        sender.release()
        #expect(await eventually { reports.map(\.status) == [.accepted(clock.date)] })
        #expect(sender.kinds(deliveredTo: .sam) == [.sos])
    }

    @Test func aSenderThatFailsAtOnceWaitsASecondBetweenTriesEvenWithNoDelay() async {
        let noWait = Backoff(initialDelay: .zero, maximumDelay: .zero, jitter: 0)
        let courier = makeCourier(retry: SafetyAlert.RetryPolicy(backoff: noWait))
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)
        await settle()
        #expect(sender.attemptCount(for: .sam) == 1)

        clock.advance(by: .seconds(1))
        #expect(await eventually { sender.attemptCount(for: .sam) == 2 })
        await clock.waitForSleepers(count: 1)
        courier.stop()
    }

    @Test func eachWaitTakesItsJitterFromTheRandomSource() async {
        let retry = SafetyAlert.RetryPolicy(backoff: Backoff(initialDelay: .seconds(8), maximumDelay: .seconds(60)))
        let courier = makeCourier(retry: retry, randomUnit: { 1 })
        var statuses: [Incident.DeliveryStatus] = []
        courier.onReport = { statuses.append($0.status) }
        sender.fail(.sam, times: 1)
        courier.send(alert(.sos), to: [.sam])

        // Half of the 8 seconds is random, and the random source says to take all of that half away.
        let tried = clock.date
        #expect(await eventually { statuses.last == .retrying(failures: 1, nextAttempt: tried.addingTimeInterval(4)) })
    }

    @Test func resumingSendsWhatWasOnItsWayAndSkipsWhatWasGivenUp() async {
        var queue = AlertQueue()
        let sos = alert(.sos)
        queue.add(sos, for: .sam, sparing: nil)
        queue.add(sos, for: .ana, sparing: nil)
        queue.giveUp(sos.id, for: .ana)
        let courier = makeCourier(queue: queue)
        await settle()
        #expect(sender.attempts.isEmpty)

        courier.resume()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
        await settle()
        #expect(sender.attemptCount(for: .ana) == 0)
        #expect(courier.queue.lines[.ana]?.map(\.isGivenUp) == [true])
    }

    @Test func stoppingEndsTheWorkAndRemovingAllForgetsTheAlerts() async {
        let courier = makeCourier()
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)

        courier.stop()
        #expect(clock.sleeperCount == 0)
        #expect(courier.queue.lines[.sam]?.count == 1)
        courier.removeAll()
        #expect(courier.isIdle)
        sender.recover(.sam)
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.delivered.isEmpty)
    }
}
