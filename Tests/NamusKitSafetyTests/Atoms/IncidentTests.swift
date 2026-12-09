import Foundation
import Testing
@testable import NamusKitSafety

/// An incident says who it alerts and whether it's ongoing, and failed everyone only when every recipient is failed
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

    @Test func itFailedEveryoneOnlyWhenEveryoneFailedBeforeTheirFirstAlertWasAccepted() {
        let allFailed = incident([
            delivery(.sam, .sos, .failed(failures: 3)),
            delivery(.ana, .sos, .failed(failures: 3))
        ])
        #expect(allFailed.hasFailedEveryone)

        let oneRetrying = incident([
            delivery(.sam, .sos, .failed(failures: 3)),
            delivery(.ana, .sos, .retrying(failures: 1, nextAttempt: testStartDate))
        ])
        #expect(oneRetrying.hasFailedEveryone == false)

        let acceptedThenFailed = incident([
            delivery(.sam, .locationUpdate, .failed(failures: 3), accepted: testStartDate),
            delivery(.ana, .sos, .failed(failures: 3))
        ])
        #expect(acceptedThenFailed.hasFailedEveryone == false)

        #expect(incident([]).hasFailedEveryone == false)
    }
}

/// A list of recipients keeps the first of each, in order.
struct RecipientTests {
    @Test func repeatsCountOnceInTheirFirstPlace() {
        #expect([Recipient.sam, .ana, .sam, .kim, .ana].withoutRepeats == [.sam, .ana, .kim])
        #expect([Recipient]().withoutRepeats.isEmpty)
    }
}

/// The states say whether an SOS is ongoing and which incident they show.
struct StateTests {
    let incident = Incident(id: UUID(), kind: .sos, startDate: testStartDate, deliveries: [])

    @Test func anSOSIsOngoingFromItsCountdownUntilItEnds() {
        #expect(SOS.State.idle.isOngoing == false)
        #expect(SOS.State.countingDown(until: testStartDate).isOngoing)
        #expect(SOS.State.active(incident).isOngoing)
        #expect(SOS.State.failed(.notSent(incident)).isOngoing)
        #expect(SOS.State.ended(incident).isOngoing == false)
        #expect(SOS.State.failed(.noRecipients).isOngoing == false)
    }

    @Test func eachSOSStateShowsItsIncident() {
        #expect(SOS.State.active(incident).incident == incident)
        #expect(SOS.State.ended(incident).incident == incident)
        #expect(SOS.State.failed(.notSent(incident)).incident == incident)
        #expect(SOS.State.idle.incident == nil)
        #expect(SOS.State.countingDown(until: testStartDate).incident == nil)
        #expect(SOS.State.failed(.noRecipients).incident == nil)
    }

    @Test func stateNamesForLogsCarryNoDetails() {
        #expect(SOS.State.countingDown(until: testStartDate).logName == "countingDown")
        #expect(SOS.State.failed(.notSent(incident)).logName == "failed(notSent)")
        #expect(CheckInTimer.State.due(since: testStartDate, escalatesAt: testStartDate).logName == "due")
        #expect(CheckInTimer.State.escalated(incident).logName == "escalated")
    }
}
