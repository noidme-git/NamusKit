import Foundation
import Testing
@testable import NamusKitSafety

/// Each recipient's alerts wait in a line, the first about each incident can go, and a new alert takes out what it
/// makes out of date, but never the one being sent.
struct AlertQueueTests {
    let incident = UUID()

    func alert(_ kind: SafetyAlert.Kind, incident: UUID? = nil) -> SafetyAlert {
        SafetyAlert(incidentID: incident ?? self.incident, kind: kind, date: testStartDate)
    }

    func kinds(_ queue: AlertQueue, for recipient: Recipient) -> [SafetyAlert.Kind] {
        queue.lines[recipient]?.map(\.alert.kind) ?? []
    }

    @Test func alertsWaitInTheOrderTheyCameForEachRecipient() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, sparing: nil)
        queue.add(alert(.locationUpdate), for: .sam, sparing: nil)
        queue.add(alert(.sos), for: .ana, sparing: nil)
        #expect(kinds(queue, for: .sam) == [.sos, .locationUpdate])
        #expect(kinds(queue, for: .ana) == [.sos])
        #expect(queue.recipients == [.sam, .ana])
        #expect(queue.count == 3)
    }

    @Test func aNewerUpdateTakesThePlaceOfTheOlderOne() {
        var queue = AlertQueue()
        queue.add(alert(.sos), for: .sam, sparing: nil)
        let older = alert(.locationUpdate)
        queue.add(older, for: .sam, sparing: nil)
        let removed = queue.add(alert(.locationUpdate), for: .sam, sparing: nil)
        #expect(removed == [older])
        #expect(kinds(queue, for: .sam) == [.sos, .locationUpdate])
    }

    @Test func theFirstAlertAboutEachIncidentCanGoUnlessItWasGivenUpOn() {
        var queue = AlertQueue()
        let (earlier, given) = (UUID(), UUID())
        let first = alert(.sos, incident: earlier)
        queue.add(first, for: .sam, sparing: nil)
        queue.add(alert(.allClear, incident: earlier), for: .sam, sparing: nil)
        let held = alert(.missedCheckIn, incident: given)
        queue.add(held, for: .sam, sparing: nil)
        queue.giveUp(held.id, for: .sam)
        let latest = alert(.sos)
        queue.add(latest, for: .sam, sparing: held.id)

        #expect(queue.alertsToGo(for: .sam).map(\.alert) == [first, latest])
        #expect(queue.alertsToGo(for: .ana).isEmpty)
    }

    @Test func anUpdateBeingSentStaysWhenANewerOneComes() {
        var queue = AlertQueue()
        let sending = alert(.locationUpdate)
        queue.add(sending, for: .sam, sparing: nil)
        let removed = queue.add(alert(.locationUpdate), for: .sam, sparing: sending.id)
        #expect(removed.isEmpty)
        #expect(kinds(queue, for: .sam) == [.locationUpdate, .locationUpdate])
    }

    @Test func theAllClearTakesThePlaceOfTheUpdatesWaitingButTheFirstAlertGoesFirst() {
        var queue = AlertQueue()
        let other = UUID()
        queue.add(alert(.allClear, incident: other), for: .sam, sparing: nil)
        queue.add(alert(.sos), for: .sam, sparing: nil)
        queue.add(alert(.locationUpdate), for: .sam, sparing: nil)
        let removed = queue.add(alert(.allClear), for: .sam, sparing: nil)
        #expect(removed.map(\.kind) == [.locationUpdate])
        #expect(kinds(queue, for: .sam) == [.allClear, .sos, .allClear])
    }

    @Test func aMissedCheckInNotTriedYetStillGoesBeforeItsAllClear() {
        var queue = AlertQueue()
        queue.add(alert(.missedCheckIn), for: .sam, sparing: nil)
        let removed = queue.add(alert(.allClear), for: .sam, sparing: nil)
        #expect(removed.isEmpty)
        #expect(kinds(queue, for: .sam) == [.missedCheckIn, .allClear])
    }

    @Test func theAllClearLeavesTheAlertBeingSent() {
        var queue = AlertQueue()
        let sending = alert(.missedCheckIn)
        queue.add(sending, for: .sam, sparing: nil)
        queue.add(alert(.locationUpdate), for: .sam, sparing: nil)
        let removed = queue.add(alert(.allClear), for: .sam, sparing: sending.id)
        #expect(removed.map(\.kind) == [.locationUpdate])
        #expect(kinds(queue, for: .sam) == [.missedCheckIn, .allClear])
    }

    @Test func aGivenUpAlertHoldsBackItsIncidentUntilTriedAgain() {
        var queue = AlertQueue()
        let sos = alert(.sos)
        queue.add(sos, for: .sam, sparing: nil)
        #expect(queue.recordFailure(of: sos.id, for: .sam) == 1)
        queue.giveUp(sos.id, for: .sam)
        queue.add(alert(.locationUpdate), for: .sam, sparing: nil)
        #expect(queue.alertsToGo(for: .sam).isEmpty)

        #expect(queue.revive() == [.sam: [sos]])
        let first = queue.alertsToGo(for: .sam).first
        #expect(first?.alert == sos)
        #expect(first?.failures == 0)
        #expect(queue.revive().isEmpty)
    }

    @Test func aNewIncidentTakesOutTheAlertsGivenUpOnAboutEarlierOnes() {
        var queue = AlertQueue()
        let earlier = alert(.allClear, incident: UUID())
        queue.add(earlier, for: .sam, sparing: nil)
        queue.giveUp(earlier.id, for: .sam)
        let waiting = alert(.allClear, incident: UUID())
        queue.add(waiting, for: .ana, sparing: nil)

        let removed = queue.add(alert(.sos), for: .sam, sparing: nil)
        #expect(removed == [earlier])
        queue.add(alert(.sos), for: .ana, sparing: nil)
        #expect(kinds(queue, for: .ana) == [.allClear, .sos])
    }

    @Test func aNewIncidentTakesOutAllThatsLeftOfOneWhoseFirstAlertWasGivenUpOn() {
        var queue = AlertQueue()
        let earlier = UUID()
        let first = alert(.sos, incident: earlier)
        queue.add(first, for: .sam, sparing: nil)
        queue.giveUp(first.id, for: .sam)
        queue.add(alert(.locationUpdate, incident: earlier), for: .sam, sparing: nil)
        queue.add(alert(.allClear, incident: earlier), for: .sam, sparing: nil)

        let removed = queue.add(alert(.sos), for: .sam, sparing: nil)
        #expect(removed.map(\.kind) == [.sos, .allClear])
        #expect(queue.alertsToGo(for: .sam).map(\.alert.incidentID) == [incident])
        #expect(queue.count == 1)
    }

    @Test func theRulesApplyAgainOnceTheAlertKeptWhileItWasSentHasFailed() {
        var queue = AlertQueue()
        let older = alert(.locationUpdate)
        queue.add(older, for: .sam, sparing: nil)
        queue.add(alert(.locationUpdate), for: .sam, sparing: older.id)
        #expect(queue.count == 2)

        #expect(queue.removeOutOfDate(for: .sam) == [older])
        #expect(kinds(queue, for: .sam) == [.locationUpdate])
        #expect(queue.removeOutOfDate(for: .sam).isEmpty)
        #expect(queue.removeOutOfDate(for: .ana).isEmpty)
    }

    @Test func aFirstAlertGivenUpOnWhileANewIncidentWaitedMakesWayForIt() {
        var queue = AlertQueue()
        let earlier = UUID()
        let sending = alert(.missedCheckIn, incident: earlier)
        queue.add(sending, for: .sam, sparing: nil)
        queue.add(alert(.allClear, incident: earlier), for: .sam, sparing: sending.id)
        queue.add(alert(.missedCheckIn), for: .sam, sparing: sending.id)
        #expect(queue.count == 3)

        queue.giveUp(sending.id, for: .sam)
        #expect(queue.removeOutOfDate(for: .sam).map(\.kind) == [.missedCheckIn, .allClear])
        #expect(queue.alertsToGo(for: .sam).map(\.alert.incidentID) == [incident])
    }

    @Test func failuresCountOnTheirOwnAlertAndNothingHappensForOneNotInTheLine() {
        var queue = AlertQueue()
        let (sos, other) = (alert(.sos), alert(.sos, incident: UUID()))
        #expect(queue.recordFailure(of: sos.id, for: .sam) == 0)
        queue.giveUp(sos.id, for: .sam)
        #expect(queue.remove(sos.id, for: .sam) == nil)
        queue.add(sos, for: .sam, sparing: nil)
        queue.add(other, for: .sam, sparing: nil)
        _ = queue.recordFailure(of: other.id, for: .sam)
        #expect(queue.recordFailure(of: other.id, for: .sam) == 2)
        #expect(queue.lines[.sam]?.map(\.failures) == [0, 2])
        #expect(queue.recordFailure(of: sos.id, for: .ana) == 0)
    }

    @Test func aLineGoesOnceItsLastAlertHasGoneAndRemoveAllForgetsEveryone() {
        var queue = AlertQueue()
        let sos = alert(.sos)
        queue.add(sos, for: .sam, sparing: nil)
        queue.add(sos, for: .ana, sparing: nil)
        #expect(queue.remove(sos.id, for: .sam)?.alert == sos)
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
            sparing: nil
        )
        _ = queue.recordFailure(of: try #require(queue.lines[.sam]?.first).alert.id, for: .sam)
        let data = try JSONEncoder().encode(queue)
        #expect(try JSONDecoder().decode(AlertQueue.self, from: data) == queue)
    }
}
