import Foundation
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

    @Test("A time a little in the future, as a clock running ahead makes, reads now")
    func future() {
        let ahead = Self.now.addingTimeInterval(60)
        let style = TimestampFormat.relativeStyle(for: ahead, now: Self.now, calendar: Self.calendar)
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
        let schedule = NewYearSchedule(calendar: Self.calendar, timeZone: kolkata)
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
}

@MainActor
struct TimestampAccessibilityTests {
    @Test("VoiceOver reads a timestamp's whole date and time in words, whatever its style shows")
    func reading() throws {
        let utc = try #require(TimeZone(identifier: "UTC"))
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = utc
        let date = try #require(calendar.date(from: DateComponents(year: 2026, month: 3, day: 9, hour: 14, minute: 5)))
        let accessibility = TimestampFormat.accessibility(date: date, calendar: calendar, timeZone: utc)
        let words = try #require(accessibility.spokenLabel)
        #expect(words.contains("Monday"))
        #expect(words.contains("March"))
        #expect(words.contains("2026"))
        #expect(!accessibility.isHidden)
    }
}
