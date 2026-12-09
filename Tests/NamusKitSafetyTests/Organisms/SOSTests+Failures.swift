import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitSafety

// MARK: - Failures and the all-clear

extension SOSTests {
    @Test func aFailedSendIsTriedAgainLaterEachTimeAndShows() async throws {
        sender.fail(.sam, times: 2)
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam], at: here)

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
        #expect(await eventually { sos.state.incident?.deliveries.first?.status == .accepted(clock.date) })
        #expect(sos.state.incident?.deliveries.first?.acceptedDate == clock.date)
        #expect(sender.attemptCount(for: .sam) == 3)
    }

    @Test func stoppingSendsTheAllClearAfterTheSOSEvenToSomeoneItsStillBeingTriedFor() async throws {
        sender.failAlways(.ana)
        let sos = makeSOS()
        try await startAndCountDown(sos, alerting: [.sam, .ana], at: here)
        #expect(await eventually {
            guard let deliveries = sos.state.incident?.deliveries, deliveries.count == 2 else { return false }
            guard case .retrying = deliveries[1].status else { return false }
            return deliveries[0].status.isAccepted
        })

        sender.recover(.ana)
        sos.stop()
        guard case .ended(let ended) = sos.state else {
            Issue.record("Not ended: \(sos.state)")
            return
        }
        #expect(ended.endDate == clock.date)
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos, .allClear] })

        // Ana's SOS waits out its retry, and the all-clear follows it: she hears of the emergency, then that it's over.
        await settle()
        #expect(sender.kinds(deliveredTo: .ana).isEmpty)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { sender.kinds(deliveredTo: .ana) == [.sos, .allClear] })
        #expect(await eventually {
            sos.state.incident?.deliveries.allSatisfy { $0.alertKind == .allClear && $0.status.isAccepted } == true
        })
        #expect(sos.state.incident?.deliveries.map(\.acceptedDate) == [ended.startDate, clock.date])
        #expect(sender.alerts(deliveredTo: .ana).allSatisfy { $0.incidentID == ended.id })

        sos.stop()
        sos.cancel()
        await settle()
        #expect(sender.delivered.count == 4)
    }

    @Test func stoppingBeforeTheSOSIsTriedSendsItAndThenTheAllClear() async throws {
        let sos = makeSOS()
        try sos.start(alerting: [.sam, .ana])
        await find(here)

        // Raised and stopped in one go, before anything is tried.
        sos.skipCountdown()
        #expect(sos.state.incident?.deliveries.map(\.status) == [.waiting, .waiting])
        sos.stop()
        #expect(sos.state.logName == "ended")

        #expect(await eventually {
            sender.kinds(deliveredTo: .sam) == [.sos, .allClear] && sender.kinds(deliveredTo: .ana) == [.sos, .allClear]
        })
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

    @Test func failingEveryoneShowsUntilItsTriedAgain() async throws {
        sender.failAlways(.sam)
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(
            locationUpdateInterval: nil,
            retry: SafetyAlert.RetryPolicy(initialDelay: .seconds(1), jitter: 0, maximumAttempts: 2)
        )))
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually {
            guard case .retrying? = sos.state.incident?.deliveries.first?.status else { return false }
            return true
        })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))

        #expect(await eventually { sos.state.logName == "failed(notSent)" })
        guard case .failed(.notSent(let incident)) = sos.state else { return }
        #expect(incident.deliveries == [delivery(.sam, .sos, .failed(failures: 2))])
        #expect(incident.hasFailedEveryone)
        #expect(sos.state.isOngoing)
        await settle()
        #expect(sender.attemptCount(for: .sam) == 2)

        sender.recover(.sam)
        sos.retry()
        #expect(await eventually { sos.state.incident?.deliveries.first?.status.isAccepted == true })
        guard case .active = sos.state else {
            Issue.record("Not active: \(sos.state)")
            return
        }
        sos.retry()
    }

    @Test func tryingAgainSendsAnAlertWaitingOutItsRetryAtOnce() async throws {
        sender.fail(.sam, times: 1)
        let sos = makeSOS(SOS.Policy(alerts: AlertPolicy(
            locationUpdateInterval: nil,
            retry: SafetyAlert.RetryPolicy(initialDelay: .seconds(60), jitter: 0)
        )))
        try await startAndCountDown(sos, alerting: [.sam], at: here)
        #expect(await eventually {
            guard case .retrying? = sos.state.incident?.deliveries.first?.status else { return false }
            return true
        })

        // A Try Again button doesn't wait out the minute.
        sos.retry()
        #expect(await eventually { sender.kinds(deliveredTo: .sam) == [.sos] })
    }
}
