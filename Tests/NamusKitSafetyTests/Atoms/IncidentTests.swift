import Foundation
import Testing
@testable import NamusKitSafety

/// An incident says who it alerts and whether it's ongoing, and reached nobody only when every recipient is failed
/// without having had its first alert.
struct IncidentTests {
    func incident(_ deliveries: [Incident.Delivery], ended: Date? = nil) -> Incident {
        Incident(id: UUID(), kind: .sos, startDate: testStartDate, endDate: ended, deliveries: deliveries)
    }

    @Test func itListsItsRecipientsInOrderAndIsOngoingUntilItEnds() {
        let ongoing = incident([delivery(.ana, .sos, .waiting), delivery(.sam, .sos, .sending)])
        #expect(ongoing.recipients == [.ana, .sam])
        #expect(ongoing.isOngoing)
        #expect(incident([], ended: testStartDate).isOngoing == false)
    }

    @Test func itReachedNobodyOnlyWhenEveryoneFailedBeforeTheirFirstAlert() {
        let allFailed = incident([
            delivery(.sam, .sos, .failed(failures: 3)),
            delivery(.ana, .sos, .failed(failures: 3))
        ])
        #expect(allFailed.hasReachedNobody)

        let oneRetrying = incident([
            delivery(.sam, .sos, .failed(failures: 3)),
            delivery(.ana, .sos, .retrying(failures: 1, nextAttempt: testStartDate))
        ])
        #expect(oneRetrying.hasReachedNobody == false)

        let reachedThenFailed = incident([
            delivery(.sam, .locationUpdate, .failed(failures: 3), reached: testStartDate),
            delivery(.ana, .sos, .failed(failures: 3))
        ])
        #expect(reachedThenFailed.hasReachedNobody == false)

        #expect(incident([]).hasReachedNobody == false)
    }
}

/// A list of recipients keeps the first of each, in order.
struct RecipientTests {
    @Test func repeatsCountOnceInTheirFirstPlace() {
        #expect([Recipient.sam, .ana, .sam, .kim, .ana].withoutRepeats == [.sam, .ana, .kim])
        #expect([Recipient]().withoutRepeats.isEmpty)
    }
}

/// The states say whether an SOS is on and which incident they show.
struct StateTests {
    let incident = Incident(id: UUID(), kind: .sos, startDate: testStartDate, deliveries: [])

    @Test func anSOSIsOnFromItsCountdownUntilItEnds() {
        #expect(SOS.State.idle.isOn == false)
        #expect(SOS.State.countingDown(until: testStartDate).isOn)
        #expect(SOS.State.active(incident).isOn)
        #expect(SOS.State.failed(.notDelivered(incident)).isOn)
        #expect(SOS.State.ended(incident).isOn == false)
        #expect(SOS.State.failed(.noRecipients).isOn == false)
    }

    @Test func eachSOSStateShowsItsIncident() {
        #expect(SOS.State.active(incident).incident == incident)
        #expect(SOS.State.ended(incident).incident == incident)
        #expect(SOS.State.failed(.notDelivered(incident)).incident == incident)
        #expect(SOS.State.idle.incident == nil)
        #expect(SOS.State.countingDown(until: testStartDate).incident == nil)
        #expect(SOS.State.failed(.noRecipients).incident == nil)
    }

    @Test func stateNamesForLogsCarryNoDetails() {
        #expect(SOS.State.countingDown(until: testStartDate).logName == "countingDown")
        #expect(SOS.State.failed(.notDelivered(incident)).logName == "failed(notDelivered)")
        #expect(CheckInTimer.State.due(since: testStartDate, escalatesAt: testStartDate).logName == "due")
        #expect(CheckInTimer.State.escalated(incident).logName == "escalated")
    }
}
