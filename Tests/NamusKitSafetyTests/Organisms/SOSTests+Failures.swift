import Foundation
import NamusKitTesting
import Testing
@testable import NamusKitSafety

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
