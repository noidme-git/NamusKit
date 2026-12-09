import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSafety

/// A plan says when the first check-in falls due, when the next does after a check-in, and which early check-ins
/// count.
struct CheckInPlanTests {
    /// A Gregorian calendar in UTC, so the dates don't depend on where the tests run.
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    let start = testStartDate
    let calendar = Self.utc

    func date(hours: Double) -> Date {
        start.addingTimeInterval(hours * 3600)
    }

    /// When `plan` says the next check-in falls due, after one checked in `checkedIn` hours from the start that
    /// answered the one due `due` hours from it.
    func next(_ plan: CheckInTimer.Plan, checkedInAt checkedIn: Double, answering due: Double) -> Date? {
        plan.nextDue(afterCheckInAt: date(hours: checkedIn), answering: date(hours: due), in: calendar)
    }

    // MARK: Validating

    @Test func aPlanWithTimesBelowZeroOrAnEmptyIntervalCantRun() {
        let plans: [CheckInTimer.Plan] = [
            CheckInTimer.Plan(schedule: .every(.zero)),
            CheckInTimer.Plan(schedule: .every(.seconds(-60))),
            CheckInTimer.Plan(schedule: .once(after: .seconds(-1))),
            CheckInTimer.Plan(schedule: .once(after: .seconds(60)), gracePeriod: .seconds(-1)),
            CheckInTimer.Plan(schedule: .once(after: .seconds(60)), earlyCheckInWindow: .seconds(-1))
        ]
        for plan in plans {
            #expect(throws: SafetyError.invalidDuration) { try plan.validate(startingAt: start, in: calendar) }
        }
    }

    @Test func aCalendarScheduleThatNamesNoDateOrNoneToComeCantRun() {
        let empty = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents()))
        #expect(throws: SafetyError.invalidSchedule) { try empty.validate(startingAt: start, in: calendar) }
        let past = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(year: 2020, month: 1, day: 1)))
        #expect(throws: SafetyError.invalidSchedule) { try past.validate(startingAt: start, in: calendar) }
    }

    @Test func aCheckInDueAtOnceOrWithNoGraceIsAllowed() throws {
        let plan = CheckInTimer.Plan(schedule: .once(after: .zero), gracePeriod: .zero)
        try plan.validate(startingAt: start, in: calendar)
    }

    // MARK: Due dates

    @Test func onceIsDueAfterItsTimeAndEndsWithACheckIn() {
        let plan = CheckInTimer.Plan(schedule: .once(after: .seconds(1800)))
        #expect(plan.firstDue(startingAt: start, in: calendar) == date(hours: 0.5))
        #expect(plan.nextDue(afterCheckInAt: date(hours: 0.2), answering: date(hours: 0.5), in: calendar) == nil)
        #expect(plan.countsEarlyCheckIn(at: start, for: date(hours: 0.5)))
    }

    @Test func everyCountsFromTheStartAndThenFromEachCheckIn() {
        let plan = CheckInTimer.Plan(schedule: .every(.seconds(7200)))
        #expect(plan.firstDue(startingAt: start, in: calendar) == date(hours: 2))
        // Early: the next is two hours from the check-in, not from when this one was due.
        #expect(next(plan, checkedInAt: 1, answering: 2) == date(hours: 3))
        // Late: the same.
        #expect(next(plan, checkedInAt: 2.5, answering: 2) == date(hours: 4.5))
        #expect(plan.countsEarlyCheckIn(at: start, for: date(hours: 2)))
    }

    @Test func aCalendarScheduleFallsDueWhenTheTimeMatches() {
        let plan = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9, minute: 30)))
        #expect(plan.firstDue(startingAt: start, in: calendar) == date(hours: 9.5))
        // Answered early or late, the next is the following day's.
        #expect(next(plan, checkedInAt: 9, answering: 9.5) == date(hours: 33.5))
        #expect(next(plan, checkedInAt: 10, answering: 9.5) == date(hours: 33.5))
        // Answered days late, the next is the one still to come.
        #expect(next(plan, checkedInAt: 60, answering: 9.5) == date(hours: 81.5))
    }

    @Test func onACalendarScheduleOnlyACheckInWithinTheWindowCountsEarly() {
        let plan = CheckInTimer.Plan(
            schedule: .calendar(matching: DateComponents(hour: 9)),
            earlyCheckInWindow: .seconds(3600)
        )
        let due = date(hours: 9)
        #expect(plan.countsEarlyCheckIn(at: date(hours: 8), for: due))
        #expect(plan.countsEarlyCheckIn(at: date(hours: 8.5), for: due))
        #expect(plan.countsEarlyCheckIn(at: date(hours: 7.99), for: due) == false)
    }

    @Test func aPlanKeepsAsJSONAndReadsBackTheSame() throws {
        let plans = [
            CheckInTimer.Plan(schedule: .once(after: .seconds(90)), gracePeriod: .seconds(30)),
            CheckInTimer.Plan(schedule: .every(.milliseconds(1500))),
            CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 7, weekday: 2)))
        ]
        for plan in plans {
            let data = try JSONEncoder().encode(plan)
            #expect(try JSONDecoder().decode(CheckInTimer.Plan.self, from: data) == plan)
        }
    }

    @Test func aPlanForLogsSaysItsKindAndTimesButNoDate() {
        let plan = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9)), gracePeriod: .seconds(60))
        #expect(plan.logDescription == "on a calendar, grace 60.0 seconds")
        #expect(CheckInTimer.Plan(schedule: .every(.seconds(5)), gracePeriod: .zero).logDescription
            == "every 5.0 seconds, grace 0.0 seconds")
    }
}

/// A value kept in a store reads back as it was, and one that can't be read throws.
struct SavedValueTests {
    @Test func aValueKeptReadsBackAndRemovingForgetsIt() throws {
        let store = InMemoryKeyValueStore()
        let saved = SavedValue<[Recipient]>(store: store, key: "people")
        #expect(try saved.load() == nil)
        try saved.save([.sam, .ana])
        #expect(try saved.load() == [.sam, .ana])
        saved.remove()
        #expect(try saved.load() == nil)
    }

    @Test func somethingThatIsntTheValueThrows() {
        let store = InMemoryKeyValueStore()
        store.save(Data("not json".utf8), to: "people")
        #expect(throws: DecodingError.self) { try SavedValue<[Recipient]>(store: store, key: "people").load() }
    }
}
