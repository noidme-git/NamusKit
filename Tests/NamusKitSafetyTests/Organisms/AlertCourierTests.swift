import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitSafety

/// The courier sends each recipient's alerts one at a time and in order, everyone at once, reports every step, and
/// takes out what a newer alert makes out of date unless it's being sent.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AlertCourierTests {
    let clock = ManualClock()
    let sender = FakeAlertSender()
    let incident = UUID()

    func makeCourier(retry: SafetyAlert.RetryPolicy = .standard, queue: AlertQueue = AlertQueue()) -> AlertCourier {
        let clock = clock
        return AlertCourier(
            queue: queue,
            sender: sender,
            retry: retry,
            stopwatch: Stopwatch(clock),
            now: { clock.date },
            log: .disabled
        )
    }

    func alert(_ kind: SafetyAlert.Kind) -> SafetyAlert {
        SafetyAlert(incidentID: incident, kind: kind, date: clock.date)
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
            "sos waiting", "sos sending", "sos delivered", "locationUpdate sending", "locationUpdate delivered"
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

    @Test func anAlertWaitingToBeTriedAgainGivesWayToTheAllClearAtOnce() async {
        let courier = makeCourier()
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)

        sender.recover(.sam)
        courier.send(alert(.allClear), to: [.sam])
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.allClear] })
        #expect(await eventually { courier.isIdle })
    }

    @Test func givingUpStopsTheLineUntilItsTriedAgain() async {
        let courier = makeCourier(retry: SafetyAlert.RetryPolicy(maximumAttempts: 1))
        var statuses: [Incident.Delivery.Status] = []
        courier.onReport = { statuses.append($0.status) }
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        #expect(await eventually { statuses.last == .failed(failures: 1) })

        courier.send(alert(.locationUpdate), to: [.sam])
        await settle()
        #expect(sender.attempts.count == 1)

        sender.recover(.sam)
        #expect(courier.retryGivenUp() == 1)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .locationUpdate] })
        #expect(courier.retryGivenUp() == 0)
    }

    @Test func resumingSendsWhatWasOnItsWayAndSkipsWhatWasGivenUp() async {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        queue.add(alert(.sos), for: .ana, keepingHead: false)
        queue.giveUp(for: .ana)
        let courier = makeCourier(queue: queue)
        await settle()
        #expect(sender.attempts.isEmpty)

        courier.resume()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
        await settle()
        #expect(sender.attemptCount(for: .ana) == 0)
        #expect(courier.queue.head(for: .ana)?.isGivenUp == true)
    }

    @Test func stoppingEndsTheWorkAndRemovingAllForgetsTheAlerts() async {
        let courier = makeCourier()
        sender.failAlways(.sam)
        courier.send(alert(.sos), to: [.sam])
        await clock.waitForSleepers(count: 1)

        courier.stop()
        #expect(clock.sleeperCount == 0)
        #expect(courier.queue.head(for: .sam) != nil)
        courier.removeAll()
        #expect(courier.isIdle)
        sender.recover(.sam)
        clock.advance(by: .seconds(600))
        await settle()
        #expect(sender.delivered.isEmpty)
    }
}
