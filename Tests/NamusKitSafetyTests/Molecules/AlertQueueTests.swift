import Foundation
import Testing
@testable import NamusKitSafety

/// Each recipient's alerts wait in a line, and a new alert takes out what it makes out of date, but never the one
/// being sent.
struct AlertQueueTests {
    let incident = UUID()

    func alert(_ kind: SafetyAlert.Kind, incident: UUID? = nil) -> SafetyAlert {
        SafetyAlert(incidentID: incident ?? self.incident, kind: kind, date: testStartDate)
    }

    func kinds(_ queue: AlertQueue, for recipient: Recipient) -> [SafetyAlert.Kind] {
        var queue = queue
        var kinds: [SafetyAlert.Kind] = []
        while let entry = queue.removeHead(for: recipient) {
            kinds.append(entry.alert.kind)
        }
        return kinds
    }

    @Test func alertsWaitInTheOrderTheyCameForEachRecipient() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        queue.add(alert(.sos), for: .ana, keepingHead: false)
        #expect(kinds(queue, for: .sam) == [.sos, .locationUpdate])
        #expect(kinds(queue, for: .ana) == [.sos])
        #expect(queue.recipients == [.sam, .ana])
        #expect(queue.count == 3)
    }

    @Test func aNewerUpdateTakesThePlaceOfTheOlderOne() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        let older = alert(.locationUpdate)
        queue.add(older, for: .sam, keepingHead: false)
        let removed = queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        #expect(removed == [older])
        #expect(kinds(queue, for: .sam) == [.sos, .locationUpdate])
    }

    @Test func anUpdateBeingSentStaysWhenANewerOneComes() {
        var queue = AlertQueue()
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        let removed = queue.add(alert(.locationUpdate), for: .sam, keepingHead: true)
        #expect(removed.isEmpty)
        #expect(kinds(queue, for: .sam) == [.locationUpdate, .locationUpdate])
    }

    @Test func theAllClearTakesThePlaceOfTheUpdatesWaitingButTheFirstAlertGoesFirst() {
        var queue = AlertQueue()
        let other = UUID()
        queue.add(alert(.allClear, incident: other), for: .sam, keepingHead: false)
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        let removed = queue.add(alert(.allClear), for: .sam, keepingHead: false)
        #expect(removed.map(\.kind) == [.locationUpdate])
        #expect(kinds(queue, for: .sam) == [.allClear, .sos, .allClear])
    }

    @Test func aMissedCheckInNotTriedYetStillGoesBeforeItsAllClear() {
        var queue = AlertQueue()
        queue.add(alert(.missedCheckIn), for: .sam, keepingHead: false)
        let removed = queue.add(alert(.allClear), for: .sam, keepingHead: false)
        #expect(removed.isEmpty)
        #expect(kinds(queue, for: .sam) == [.missedCheckIn, .allClear])
    }

    @Test func theAllClearLeavesTheAlertBeingSent() {
        var queue = AlertQueue()
        queue.add(alert(.missedCheckIn), for: .sam, keepingHead: false)
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        let removed = queue.add(alert(.allClear), for: .sam, keepingHead: true)
        #expect(removed.map(\.kind) == [.locationUpdate])
        #expect(kinds(queue, for: .sam) == [.missedCheckIn, .allClear])
    }

    @Test func aGivenUpAlertHoldsBackItsIncidentUntilTriedAgain() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        #expect(queue.recordFailure(for: .sam) == 1)
        queue.giveUp(for: .sam)
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: false)
        #expect(queue.head(for: .sam)?.isGivenUp == true)

        #expect(queue.revive() == [.sam])
        let head = queue.head(for: .sam)
        #expect(head?.isGivenUp == false)
        #expect(head?.failures == 0)
        #expect(queue.revive().isEmpty)
    }

    @Test func aNewIncidentTakesOutTheAlertsGivenUpOnAboutEarlierOnes() {
        var queue = AlertQueue()
        let earlier = alert(.allClear, incident: UUID())
        queue.add(earlier, for: .sam, keepingHead: false)
        queue.giveUp(for: .sam)
        let waiting = alert(.allClear, incident: UUID())
        queue.add(waiting, for: .ana, keepingHead: false)

        let removed = queue.add(alert(.sos), for: .sam, keepingHead: false)
        #expect(removed == [earlier])
        queue.add(alert(.sos), for: .ana, keepingHead: false)
        #expect(kinds(queue, for: .ana) == [.allClear, .sos])
    }

    @Test func aNewIncidentTakesOutAllThatsLeftOfOneWhoseFirstAlertWasGivenUpOn() {
        var queue = AlertQueue()
        let earlier = UUID()
        queue.add(alert(.sos, incident: earlier), for: .sam, keepingHead: false)
        queue.giveUp(for: .sam)
        queue.add(alert(.locationUpdate, incident: earlier), for: .sam, keepingHead: false)
        queue.add(alert(.allClear, incident: earlier), for: .sam, keepingHead: false)

        let removed = queue.add(alert(.sos), for: .sam, keepingHead: false)
        #expect(removed.map(\.kind) == [.sos, .allClear])
        #expect(queue.head(for: .sam)?.alert.incidentID == incident)
        #expect(queue.count == 1)
    }

    @Test func theRulesApplyAgainOnceTheAlertKeptWhileItWasSentHasFailed() {
        var queue = AlertQueue()
        let older = alert(.locationUpdate)
        queue.add(older, for: .sam, keepingHead: false)
        queue.add(alert(.locationUpdate), for: .sam, keepingHead: true)
        #expect(queue.count == 2)

        #expect(queue.removeOutOfDate(for: .sam) == [older])
        #expect(kinds(queue, for: .sam) == [.locationUpdate])
        #expect(queue.removeOutOfDate(for: .sam).isEmpty)
        #expect(queue.removeOutOfDate(for: .ana).isEmpty)
    }

    @Test func aFirstAlertGivenUpOnWhileANewIncidentWaitedMakesWayForIt() {
        var queue = AlertQueue()
        let earlier = UUID()
        queue.add(alert(.missedCheckIn, incident: earlier), for: .sam, keepingHead: false)
        queue.add(alert(.allClear, incident: earlier), for: .sam, keepingHead: true)
        queue.add(alert(.missedCheckIn), for: .sam, keepingHead: true)
        #expect(queue.count == 3)

        queue.giveUp(for: .sam)
        #expect(queue.removeOutOfDate(for: .sam).map(\.kind) == [.missedCheckIn, .allClear])
        #expect(queue.head(for: .sam)?.alert.incidentID == incident)
    }

    @Test func failuresCountOnTheFirstAlertAndNothingHappensForAnEmptyLine() {
        var queue = AlertQueue()
        #expect(queue.recordFailure(for: .sam) == 0)
        queue.giveUp(for: .sam)
        #expect(queue.removeHead(for: .sam) == nil)
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        _ = queue.recordFailure(for: .sam)
        #expect(queue.recordFailure(for: .sam) == 2)
    }

    @Test func aLineGoesOnceItsLastAlertHasGoneAndRemoveAllForgetsEveryone() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, keepingHead: false)
        queue.add(alert(.sos), for: .ana, keepingHead: false)
        queue.removeHead(for: .sam)
        #expect(queue.recipients == [.ana])
        queue.removeAll()
        #expect(queue.isEmpty)
    }

    @Test func itKeepsAsJSONAndReadsBackTheSame() throws {
        var queue = AlertQueue()
        let location = sampleLocation(at: testStartDate)
        queue.add(
            SafetyAlert(incidentID: incident, kind: .sos, date: testStartDate, location: location),
            for: .sam,
            keepingHead: false
        )
        _ = queue.recordFailure(for: .sam)
        let data = try JSONEncoder().encode(queue)
        #expect(try JSONDecoder().decode(AlertQueue.self, from: data) == queue)
    }
}
