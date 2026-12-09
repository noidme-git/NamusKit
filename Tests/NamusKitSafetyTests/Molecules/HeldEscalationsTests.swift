import Foundation
import Testing
@testable import NamusKitSafety

/// What the escalation scheduler may hold: a call that didn't confirm leaves its incident possibly held, a removal
/// clears it, a schedule is confirmed only while it's still wanted, and the next call removes what isn't wanted
/// before it schedules what is.
struct HeldEscalationsTests {
    typealias Held = CheckInTimer.HeldEscalations

    /// A missed check-in for a new incident, or for `incidentID`, going at `seconds` after the tests' start.
    func escalation(_ incidentID: UUID = UUID(), at seconds: Double = 600) -> CheckInTimer.Escalation {
        let alert = SafetyAlert(
            incidentID: incidentID,
            kind: .missedCheckIn,
            date: testStartDate.addingTimeInterval(seconds)
        )
        return CheckInTimer.Escalation(alert: alert, recipients: [.sam])
    }

    @Test func aScheduleCountsAsHeldFromBeforeItGoesUntilItsConfirmed() {
        let target = escalation()
        var held = Held()
        #expect(held.nextCall(toward: target) == .schedule(target))

        held.willMake(.schedule(target))
        #expect(held.isEmpty == false)
        #expect(held.unconfirmed == [target.incidentID])
        // Failed: it's still tried, and still counts as held.
        #expect(held.nextCall(toward: target) == .schedule(target))

        held.didMake(.schedule(target), toward: target)
        #expect(held.confirmed == target)
        #expect(held.unconfirmed.isEmpty)
        #expect(held.nextCall(toward: target) == nil)
    }

    @Test func aScheduleThatMayHaveGoneIsRemovedWhenNothingIsWanted() {
        let target = escalation()
        var held = Held()
        held.willMake(.schedule(target))
        // Its answer was lost, and then the check-ins stopped.
        #expect(held.nextCall(toward: nil) == .remove(incidentID: target.incidentID))

        held.didMake(.remove(incidentID: target.incidentID), toward: nil)
        #expect(held.isEmpty)
        #expect(held.nextCall(toward: nil) == nil)
    }

    @Test func aScheduleTheTargetReplacedOnItsWayStaysUnconfirmed() {
        let first = escalation()
        var held = Held()
        held.willMake(.schedule(first))
        held.didMake(.schedule(first), toward: nil)
        #expect(held.confirmed == nil)
        #expect(held.nextCall(toward: nil) == .remove(incidentID: first.incidentID))

        // A new date for the same incident is scheduled over it.
        let later = escalation(first.incidentID, at: 900)
        #expect(held.nextCall(toward: later) == .schedule(later))
    }

    @Test func aNewDateForTheHeldIncidentLeavesItUnconfirmedUntilItsConfirmed() {
        let first = escalation()
        var held = Held()
        held.willMake(.schedule(first))
        held.didMake(.schedule(first), toward: first)

        let later = escalation(first.incidentID, at: 900)
        held.willMake(.schedule(later))
        // The scheduler holds the old date or the new: neither is confirmed.
        #expect(held.confirmed == nil)
        #expect(held.nextCall(toward: nil) == .remove(incidentID: first.incidentID))
        #expect(held.nextCall(toward: later) == .schedule(later))
    }

    @Test func whatsHeldForAnotherIncidentIsRemovedBeforeTheTargetIsScheduled() {
        let old = escalation()
        let next = escalation()
        var held = Held()
        held.willMake(.schedule(old))
        held.didMake(.schedule(old), toward: old)

        #expect(held.nextCall(toward: next) == .remove(incidentID: old.incidentID))
        held.didMake(.remove(incidentID: old.incidentID), toward: next)
        #expect(held.nextCall(toward: next) == .schedule(next))
    }

    @Test func forAWipeOnlyTheIncidentsAreKept() throws {
        let target = escalation()
        var held = Held()
        held.willMake(.schedule(target))
        held.didMake(.schedule(target), toward: target)

        held.keepIncidentsOnly()
        #expect(held.confirmed == nil)
        #expect(held.unconfirmed == [target.incidentID])
        #expect(held.nextCall(toward: nil) == .remove(incidentID: target.incidentID))
        let kept = try #require(String(bytes: try JSONEncoder().encode(held), encoding: .utf8))
        #expect(kept.contains("zebra") == false)
    }
}
