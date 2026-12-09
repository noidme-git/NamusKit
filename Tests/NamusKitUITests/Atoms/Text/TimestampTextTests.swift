import Foundation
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

    @Test("A relative time says how long ago, in short units", arguments: [
        (-7_200.0, "2 hr. ago"),
        (-300, "5 min. ago"),
        (-259_200, "3 days ago"),
        (0, "now")
    ])
    func relative(offset: TimeInterval, shown: String) {
        let date = Self.now.addingTimeInterval(offset)
        let style = TimestampFormat.relativeStyle(for: date, now: Self.now, calendar: Self.calendar)
        #expect(Self.now.formatted(style.locale(Self.unitedStates)) == shown)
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

    /// The style of `date` at ``now``, in UTC.
    private static func dateStyle(for date: Date) -> Date.FormatStyle {
        TimestampFormat.dateStyle(for: date, now: now, calendar: calendar, timeZone: utc)
    }

    @Test("A time of day is on the locale's clock")
    func time() {
        let style = TimestampFormat.timeStyle(calendar: Self.calendar, timeZone: Self.utc)
        #expect(Self.now.formatted(style.locale(Self.unitedStates)) == "12:53 AM")
    }

    @Test("VoiceOver hears the weekday, the full date and the time", arguments: [
        (india, "Monday, 30 November 2026 at 12:53 AM"),
        (unitedStates, "Monday, November 30, 2026 at 12:53 AM")
    ])
    func spoken(locale: Locale, words: String) {
        let style = TimestampFormat.spokenStyle(calendar: Self.calendar, timeZone: Self.utc)
        #expect(Self.now.formatted(style.locale(locale)) == words)
    }
}
