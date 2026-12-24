import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct TimestampTextTests {
    /// Monday, 30 November 2026, 00:53:20 UTC: the injected clock.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)
    static let utc = TimeZone.gmt
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        return calendar
    }()

    static let india = Locale(identifier: "en_IN")
    static let unitedStates = Locale(identifier: "en_US")

    @Test("A relative time says how long ago, in short units, and under a minute reads now", arguments: [
        (-7_200.0, "2 hr. ago"),
        (-300, "5 min. ago"),
        (-259_200, "3 days ago"),
        (-60, "1 min. ago"),
        (-59, "now"),
        (-30, "now"),
        (0, "now")
    ])
    func relative(offset: TimeInterval, shown: String) {
        let date = Self.now.addingTimeInterval(offset)
        let style = TimestampFormat.relativeStyle(for: date, now: Self.now, calendar: Self.calendar)
        #expect(Self.now.formatted(style.locale(Self.unitedStates)) == shown)
    }

    /// A minutely update's first `now` is the start of the current minute, not the moment it starts: with seconds
    /// allowed, something 40 s old read "15 sec. ago" until the next minute.
    @Test("Under a minute reads now against the start of the minute a minutely update gives", arguments: [
        -40.0, // 20 s before the start of the minute
        0 // after the start of the minute, as a minutely update sees what came in since
    ])
    func flooredNow(offset: TimeInterval) throws {
        let floored = try #require(Self.calendar.dateInterval(of: .minute, for: Self.now)).start
        let date = Self.now.addingTimeInterval(offset)
        let style = TimestampFormat.relativeStyle(for: date, now: floored, calendar: Self.calendar)
        #expect(floored.formatted(style.locale(Self.unitedStates)) == "now")
    }

    @Test("Any time in the future, as a clock running ahead makes, reads now", arguments: [
        60, // a minute ahead
        30 * 86_400 // a month ahead
    ] as [TimeInterval])
    func future(ahead: TimeInterval) {
        let date = Self.now.addingTimeInterval(ahead)
        let style = TimestampFormat.relativeStyle(for: date, now: Self.now, calendar: Self.calendar)
        #expect(Self.now.formatted(style.locale(Self.unitedStates)) == "now")
    }

    @Test("A date leaves out the year while it's this year")
    func date() {
        let thisYear = Self.now.addingTimeInterval(-5 * 86_400)
        let lastYear = Self.now.addingTimeInterval(-400 * 86_400)
        #expect(thisYear.formatted(Self.dateStyle(for: thisYear).locale(Self.india)) == "25 Nov")
        #expect(lastYear.formatted(Self.dateStyle(for: lastYear).locale(Self.india)) == "26 Oct 2025")
    }

    @Test("A date's year is the year where it's shown, in the environment's time zone")
    func yearInTimeZone() throws {
        // 31 December 2025, 20:00 UTC is already 1 January 2026 in India.
        let newYearsEve = Date(timeIntervalSince1970: 1_767_211_200)
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let newYear = Date(timeIntervalSince1970: 1_767_225_600 + 86_400) // 2 January 2026 UTC
        let style = TimestampFormat.dateStyle(
            for: newYearsEve,
            now: newYear,
            calendar: Self.calendar,
            timeZone: kolkata
        )
        #expect(newYearsEve.formatted(style.locale(Self.india)) == "1 Jan")
    }

    @Test("A date updates now, then only as each new year starts where it's shown")
    func newYears() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let schedule = CalendarBoundarySchedule(.year, calendar: Self.calendar, timeZone: kolkata)
        let dates = Array(schedule.entries(from: Self.now, mode: .normal).prefix(3))
        // 1 January 2027 and 2028 at midnight in India: 18:30 UTC the day before.
        #expect(dates == [
            Self.now,
            Date(timeIntervalSince1970: 1_798_741_800),
            Date(timeIntervalSince1970: 1_830_277_800)
        ])
    }

    /// The style of `date` at ``now``, in UTC.
    private static func dateStyle(for date: Date) -> Date.FormatStyle {
        TimestampFormat.dateStyle(for: date, now: now, calendar: calendar, timeZone: utc)
    }

    @Test("A time of day is on the locale's clock")
    func time() {
        let style = TimestampFormat.timeStyle(calendar: Self.calendar, timeZone: Self.utc)
        // A 12-hour clock puts a narrow no-break space before AM and PM.
        #expect(Self.now.formatted(style.locale(Self.unitedStates)) == "12:53\u{202F}AM")
    }

    @Test("VoiceOver hears the weekday, the full date and the time", arguments: [
        (india, "Monday, 30 November 2026 at 12:53\u{202F}AM"),
        (unitedStates, "Monday, November 30, 2026 at 12:53\u{202F}AM")
    ])
    func spoken(locale: Locale, words: String) {
        let style = TimestampFormat.spokenStyle(calendar: Self.calendar, timeZone: Self.utc)
        #expect(Self.now.formatted(style.locale(locale)) == words)
    }

    // MARK: - The styles that name days

    /// `style`'s words for `date` at ``now``, in UTC, in India's English.
    private static func words(_ style: TimestampText.Style, _ date: Date) -> ViewAccessibility.Words {
        TimestampFormat.words(style, at: moment(date))
    }

    /// `date` at ``now``, in UTC, in India's English.
    private static func moment(_ date: Date) -> TimestampMoment {
        TimestampMoment(date: date, now: now, calendar: calendar, timeZone: utc, locale: india)
    }

    /// The day `offset` days before ``now``'s, at 08:00 UTC.
    private static func day(_ offset: Int) -> Date {
        let start = calendar.startOfDay(for: now)
        return calendar.date(byAdding: DateComponents(day: -offset, hour: 8), to: start) ?? start
    }

    @Test("Days are today, yesterday, the five before it, or earlier, counted where the date is shown", arguments: [
        (0, TimestampDay.today), (1, .yesterday), (2, .thisWeek), (6, .thisWeek), (7, .earlier), (400, .earlier),
        (-1, .earlier)
    ] as [(Int, TimestampDay)])
    func days(offset: Int, expected: TimestampDay) {
        #expect(TimestampDay(Self.day(offset), now: Self.now, calendar: Self.calendar, timeZone: Self.utc) == expected)
    }

    @Test("A day starts at midnight where it's shown, not in UTC")
    func dayInTimeZone() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        // 23:00 UTC on Sunday 29 November is 04:30 on Monday 30 November in India: the same day as now there.
        let lateSunday = Date(timeIntervalSince1970: 1_795_993_200)
        #expect(TimestampDay(lateSunday, now: Self.now, calendar: Self.calendar, timeZone: Self.utc) == .yesterday)
        #expect(TimestampDay(lateSunday, now: Self.now, calendar: Self.calendar, timeZone: kolkata) == .today)
    }

    @Test("A list row's time is the time today, Yesterday, the weekday this week, else a short date")
    func compact() {
        let time = TimestampFormat.timeStyle(calendar: Self.calendar, timeZone: Self.utc).locale(Self.india)
        #expect(Self.words(.compact, Self.day(0)) == .formatted(Self.day(0), format: time))
        #expect(Self.words(.compact, Self.day(1)).string(in: Self.india) == "Yesterday")
        #expect(Self.words(.compact, Self.day(3)).string(in: Self.india) == "Friday")
        #expect(Self.words(.compact, Self.day(10)).string(in: Self.india) == "20/11/2026")
    }

    @Test("A day notice is Today, Yesterday, the weekday this week, else the full date")
    func dayNotice() {
        #expect(Self.words(.day, Self.day(0)).string(in: Self.india) == "Today")
        #expect(Self.words(.day, Self.day(1)).string(in: Self.india) == "Yesterday")
        #expect(Self.words(.day, Self.day(5)).string(in: Self.india) == "Wednesday")
        #expect(Self.words(.day, Self.day(10)).string(in: Self.india) == "20 November 2026")
    }

    @Test("A last-seen line names the day and the time, or the date a week on")
    func lastSeen() {
        let time = TimestampFormat.timeStyle(calendar: Self.calendar, timeZone: Self.utc).locale(Self.india)
        let shown = Self.day(0).formatted(time)
        #expect(Self.words(.lastSeen, Self.day(0)).string(in: Self.india) == "last seen today at \(shown)")
        #expect(Self.words(.lastSeen, Self.day(1)).string(in: Self.india) == "last seen yesterday at \(shown)")
        #expect(Self.words(.lastSeen, Self.day(2)).string(in: Self.india) == "last seen Saturday at \(shown)")
        #expect(Self.words(.lastSeen, Self.day(10)).string(in: Self.india) == "last seen 20 Nov")
        #expect(Self.words(.lastSeen, Self.day(400)).string(in: Self.india) == "last seen 26 Oct 2025")
    }

    @Test("VoiceOver hears a full date and time, a day's date without the time, and a last-seen line as written")
    func readings() {
        let spoken = TimestampFormat.spokenStyle(calendar: Self.calendar, timeZone: Self.utc)
        for style in [TimestampText.Style.relative, .date, .time, .compact] {
            let accessibility = TimestampFormat.accessibility(style, at: Self.moment(Self.day(3)))
            #expect(accessibility == .reading(.formatted(Self.day(3), format: spoken)))
            #expect(accessibility.value == nil && accessibility.traits == [] && !accessibility.isHidden)
        }
        let day = TimestampFormat.accessibility(.day, at: Self.moment(Self.day(1)))
        #expect(day.englishLabel == "Sunday, 29 November 2026")
        let lastSeen = TimestampFormat.accessibility(.lastSeen, at: Self.moment(Self.day(1)))
        #expect(lastSeen == .reading(Self.words(.lastSeen, Self.day(1))))
    }

    @Test("The styles that name days update as each day starts where they're shown, and a time never does")
    func dailyUpdates() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let daily = CalendarBoundarySchedule(.day, calendar: Self.calendar, timeZone: kolkata)
        // Midnight in India is 18:30 UTC the day before.
        #expect(Array(daily.entries(from: Self.now, mode: .normal).prefix(3)) == [
            Self.now,
            Date(timeIntervalSince1970: 1_796_063_400),
            Date(timeIntervalSince1970: 1_796_149_800)
        ])
        let never = CalendarBoundarySchedule(nil, calendar: Self.calendar, timeZone: kolkata)
        #expect(Array(never.entries(from: Self.now, mode: .normal)) == [Self.now])
        #expect(TimestampText.Style.compact.updateUnit == .day)
        #expect(TimestampText.Style.day.updateUnit == .day)
        #expect(TimestampText.Style.lastSeen.updateUnit == .day)
        #expect(TimestampText.Style.relative.updateUnit == .minute)
        #expect(TimestampText.Style.date.updateUnit == .year)
        #expect(TimestampText.Style.time.updateUnit == nil)
    }
}
