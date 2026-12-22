import Foundation
import NamusKitCore
import NamusKitTesting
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

    @Test func onADayTheTimeDoesntExistTheCheckInFallsDueAtTheNextTimeThatDoes() throws {
        var london = Calendar(identifier: .gregorian)
        london.timeZone = try #require(TimeZone(identifier: "Europe/London"))
        func date(day: Int, hour: Int, minute: Int = 0) throws -> Date {
            try #require(london.date(from: DateComponents(year: 2026, month: 3, day: day, hour: hour, minute: minute)))
        }
        // The clocks go forward from 01:00 to 02:00 on 29 March 2026, so that day has no 01:30.
        let plan = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 1, minute: 30)))
        let due = plan.firstDue(startingAt: try date(day: 28, hour: 12), in: london)
        #expect(due == (try date(day: 29, hour: 2)))
        // The day after has its 01:30 again.
        let next = plan.nextDue(afterCheckInAt: try date(day: 29, hour: 2), answering: try #require(due), in: london)
        #expect(next == (try date(day: 30, hour: 1, minute: 30)))
    }

    @Test func aPlanForLogsSaysItsKindAndGraceButNoTimeOfDay() {
        let plan = CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9)), gracePeriod: .seconds(60))
        #expect(plan.logDescription == "on a calendar, grace 60.0 seconds")
        #expect(CheckInTimer.Plan(schedule: .every(.seconds(5)), gracePeriod: .zero).logDescription
            == "repeating, grace 0.0 seconds")
        #expect(CheckInTimer.Plan(schedule: .once(after: .seconds(1800))).logDescription == "once, grace 900.0 seconds")
    }
}

/// A value kept in a file reads back as it was. One a newer version of the kit wrote stays as it is, unread; one that
/// can never be read is forgotten; and one that can't be read now stays as it is, neither replaced nor removed, until a
/// later load reads it.
struct SavedValueTests {
    let store = InMemoryFileStore()

    func saved(in store: any FileStore) -> SavedValue<[Recipient]> {
        SavedValue(store: store, path: "people", name: "people", log: .disabled)
    }

    /// Keeps `people` as a launch does: it reads what's kept first.
    func keep(_ people: [Recipient]) {
        var saved = saved(in: store)
        _ = saved.load()
        saved.keep(people)
    }

    @Test func aValueKeptReadsBackAndKeepingNothingForgetsIt() throws {
        var people = saved(in: store)
        #expect(people.load().isNothing)
        people.keep([.sam, .ana])
        #expect(people.isKept)
        var later = saved(in: store)
        #expect(later.load().value == [.sam, .ana])
        later.keep(nil)
        #expect(try store.load("people") == nil)
        #expect(later.isKept == false)
    }

    @Test func theFileIsTheFormsVersionNumberThenTheValueAsJSON() throws {
        keep([.sam])
        #expect(try store.load("people") == Data([1]) + Data(#"[{"id":"zebra-sam"}]"#.utf8))
    }

    @Test func aFileANewerVersionWroteStaysAsItIsUntilAVersionThatReadsItRuns() throws {
        let newer = Data([2]) + Data(#"{"people":[{"id":"zebra-sam"}]}"#.utf8)
        try store.save(newer, to: "people")
        var people = saved(in: store)
        #expect(people.load().isNewerForm)
        #expect(people.isAvailable == false)

        people.keep(nil)
        people.keep([.ana])
        #expect(try store.load("people") == newer)
        try people.forget()
        #expect(try store.load("people") == nil)
    }

    @Test(arguments: [
        Data(),
        Data([1]) + Data("not json".utf8),
        Data([0]) + Data(#"[{"id":"zebra-sam"}]"#.utf8)
    ])
    func somethingThatIsntTheValueIsForgotten(file: Data) throws {
        try store.save(file, to: "people")
        var people = saved(in: store)
        #expect(people.load().isNothing)
        #expect(try store.load("people") == nil)
        people.keep([.ana])
        #expect(try store.load("people") != nil)
    }

    @Test func aFileThatCantBeReadNowStaysUntilALaterLoadReadsIt() throws {
        keep([.sam])
        let kept = try store.load("people")
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        var people = saved(in: locked)
        #expect(people.load().isUnavailable)
        #expect(people.isAvailable == false)

        // Neither keeping nothing nor keeping something else touches it, as this launch never read it.
        people.keep(nil)
        people.keep([.ana])
        #expect(try store.load("people") == kept)

        locked.stopFailing()
        #expect(people.load().value == [.sam])
        people.keep([.ana])
        #expect(saved(in: store).loadedValue == [.ana])
    }

    @Test func forgettingRemovesAFileThatCantBeReadAndWhatsKeptThenReplacesNothing() throws {
        keep([.sam])
        let locked = FaultInjectingFileStore(store)
        locked.fail([.load], with: CoreError.deviceLocked)
        var people = saved(in: locked)
        #expect(people.load().isUnavailable)
        try people.forget()
        #expect(try store.load("people") == nil)
        people.keep([.ana])
        #expect(try store.load("people") != nil)
    }
}

extension SavedValue {
    /// The value a fresh load reads, or nil for none.
    var loadedValue: Value? {
        var copy = self
        return copy.load().value
    }
}

extension SavedValue.Loaded {
    /// The value read, or nil when there's none or it can't be read.
    var value: Value? {
        if case .value(let value) = self { value } else { nil }
    }

    /// Whether nothing was kept.
    var isNothing: Bool {
        if case .nothing = self { true } else { false }
    }

    /// Whether what's kept can't be read now.
    var isUnavailable: Bool {
        if case .unavailable = self { true } else { false }
    }

    /// Whether what's kept is in a form this version doesn't read.
    var isNewerForm: Bool {
        if case .newerForm = self { true } else { false }
    }
}
