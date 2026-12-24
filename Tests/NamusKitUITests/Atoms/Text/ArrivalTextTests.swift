import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The days something arrives on, written from a fixed moment, calendar, time zone and locale, so every case reads the
/// same on any day it runs. The expected words are what the system's own date formats write, read off a probe:
/// English ranges put a thin space either side of the dash.
struct ArrivalFormatStyleTests {
    static let india = Locale(identifier: "en_IN")
    static let calendar = Calendar(identifier: .gregorian)
    static let kolkata = TimeZone(identifier: "Asia/Kolkata") ?? .gmt
    /// Saturday 19 December 2026, 10:00 in Kolkata.
    static let now = day(19, hour: 10)

    /// Noon on `day` of December 2026 in Kolkata, or the hour and month given.
    static func day(_ day: Int, month: Int = 12, year: Int = 2026, hour: Int = 12, minute: Int = 0) -> Date {
        var components = DateComponents(year: year, month: month, day: day, hour: hour, minute: minute)
        components.timeZone = kolkata
        return calendar.date(from: components) ?? .distantPast
    }

    /// The style as the tests write with it, from ``now``.
    static func style(
        namesDays: Bool = true,
        locale: Locale = india,
        now: Date = now,
        capitalization: FormatStyleCapitalizationContext = .unknown
    ) -> ArrivalFormatStyle {
        ArrivalFormatStyle(
            namesDays: namesDays,
            locale: locale,
            calendar: calendar,
            timeZone: kolkata,
            now: now,
            capitalizationContext: capitalization
        )
    }

    /// A thin space, a dash and a thin space: how English writes the dash of a range.
    static let dash = "\u{2009}–\u{2009}"

    @Test("A day near now is named in the system's own words; a later one is written as its date", arguments: [
        (day(19, hour: 18), "today"),
        (day(20, hour: 9), "tomorrow"),
        (day(21), "Monday"),
        (day(25), "Friday"),
        (day(26), "Sat, 26 Dec"),
        (day(17), "Thu, 17 Dec")
    ])
    func namedDays(arrival: Date, words: String) {
        #expect(Self.style().format(arrival...arrival) == words)
    }

    @Test("Days are counted by the calendar, not by hours: half past midnight is tomorrow at half past eleven")
    func countsCalendarDays() {
        let lateTonight = Self.day(19, hour: 23, minute: 30)
        let arrival = Self.day(20, hour: 0, minute: 30)
        #expect(Self.style(now: lateTonight).format(arrival...arrival) == "tomorrow")
    }

    @Test("A range is its first and last day; a range within one day is that day")
    func ranges() {
        #expect(Self.style().format(Self.day(24)...Self.day(26)) == "24\(Self.dash)26 Dec")
        let overNewYear = Self.day(30)...Self.day(2, month: 1, year: 2027)
        #expect(Self.style().format(overNewYear) == "30 Dec 2026\(Self.dash)2 Jan 2027")
        #expect(Self.style().format(Self.day(21, hour: 9)...Self.day(21, hour: 18)) == "Monday")
    }

    @Test("Without named days, every day is its date with its weekday, as a delivery check shows it")
    func datesOnly() {
        let style = Self.style(namesDays: false)
        #expect(style.format(Self.day(20)...Self.day(20)) == "Sun, 20 Dec")
        #expect(style.format(Self.day(24)...Self.day(26)) == "Thu, 24\(Self.dash)Sat, 26 Dec")
    }

    @Test("VoiceOver hears every name in full", arguments: [
        (day(20)...day(20), "tomorrow"),
        (day(21)...day(21), "Monday"),
        (day(26)...day(26), "Saturday, 26 December"),
        (day(24)...day(26), "24\(dash)26 December")
    ])
    func spoken(arrival: ClosedRange<Date>, words: String) {
        #expect(Self.style().spoken.format(arrival) == words)
    }

    @Test("The date's order, and the words for days, are the locale's")
    func locales() {
        let unitedStates = Locale(identifier: "en_US")
        #expect(Self.style(locale: unitedStates).format(Self.day(26)...Self.day(26)) == "Sat, Dec 26")
        #expect(Self.style(locale: unitedStates).format(Self.day(24)...Self.day(26)) == "Dec 24\(Self.dash)26")
        #expect(Self.style(locale: Locale(identifier: "ta_IN")).format(Self.day(20)...Self.day(20)) == "நாளை")
        #expect(Self.style().locale(unitedStates).format(Self.day(26)...Self.day(26)) == "Sat, Dec 26")
    }

    /// Before, only the kit's own view could ask for the capital: the public initialiser had no way to.
    @Test("An app's sentence that starts with the days asks for a capital, and a named day takes one")
    func capitalised() {
        var style = ArrivalFormatStyle(
            locale: Self.india,
            calendar: Self.calendar,
            timeZone: Self.kolkata,
            capitalizationContext: .beginningOfSentence
        )
        style.now = Self.now
        #expect(style.format(Self.day(19)...Self.day(19)) == "Today")
        #expect(style.format(Self.day(20)...Self.day(20)) == "Tomorrow")
        #expect(ArrivalFormatStyle().capitalizationContext == .unknown, "inside a sentence unless the app says")
    }

    /// The app's own sentence, as the format's documentation shows it: SwiftUI gives it the reader's locale. A range
    /// names no days, so it reads the same whenever the test runs.
    @MainActor
    @Test("The format goes in the app's own sentence")
    func inTheAppsSentence() {
        let range = Self.day(24)...Self.day(26)
        #expect(Text("Arrives \(range, format: .arrival)").spokenWords == "Arrives 24\(Self.dash)26 Dec")
    }

    @Test("A delivery check writes its arrival as dates, the look it had before the format")
    func deliveryCheckKeepsItsDates() {
        let style = DeliveryCheckLook.arrivalStyle(calendar: Self.calendar, timeZone: Self.kolkata).locale(Self.india)
        #expect(!style.namesDays)
        #expect(style.format(Self.day(24)...Self.day(26)) == "Thu, 24\(Self.dash)Sat, 26 Dec")
    }
}

/// The view: nothing for an unknown arrival, a capital where it starts its line, and the days in full words for
/// VoiceOver. The days it draws are in the past, so none is named, whenever the test runs.
@MainActor
struct ArrivalTextTests {
    /// `arrival` in a view, in the tests' calendar and time zone.
    static func view(_ arrival: ClosedRange<Date>?) -> some View {
        ArrivalText(arrival)
            .environment(\.calendar, ArrivalFormatStyleTests.calendar)
            .environment(\.timeZone, ArrivalFormatStyleTests.kolkata)
    }

    @Test("An unknown arrival draws nothing, and gives VoiceOver nothing")
    func unknown() {
        #expect(OffscreenDrawing.image(of: Self.view(nil)) == nil)
        #expect(AppliedAccessibilityReading.values(in: Self.view(nil)).isEmpty)
    }

    @Test("The view starts its own line, so a named day takes a capital")
    func startsItsLine() {
        let style = ArrivalText.style(
            namesDays: true,
            now: ArrivalFormatStyleTests.now,
            calendar: ArrivalFormatStyleTests.calendar,
            timeZone: ArrivalFormatStyleTests.kolkata
        )
        let tomorrow = ArrivalFormatStyleTests.day(20)
        #expect(style.locale(ArrivalFormatStyleTests.india).format(tomorrow...tomorrow) == "Tomorrow")
    }

    @Test("VoiceOver reads the days in full words")
    func reading() {
        let day = ArrivalFormatStyleTests.day(17)
        let single = AppliedAccessibilityReading.values(in: Self.view(day...day))
        #expect(single.map(\.englishLabel) == ["Thursday, 17 December"])
        let range = ArrivalFormatStyleTests.day(14)...ArrivalFormatStyleTests.day(16)
        let ranged = AppliedAccessibilityReading.values(in: Self.view(range))
        #expect(ranged.map(\.englishLabel) == ["14\(ArrivalFormatStyleTests.dash)16 December"])
    }
}
