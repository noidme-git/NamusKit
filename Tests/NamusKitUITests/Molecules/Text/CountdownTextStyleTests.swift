import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

/// A countdown in coarser steps: in hours and minutes for a cut-off, "3 hrs, 20 min", updating each minute; in days
/// for a window of days, "in 5 days", "tomorrow", "today", updating as each day starts. Both in the system's words,
/// with the warning's colour near the end, the app's words after it and the phase log, as the clock has.
@MainActor
struct CountdownTextStyleTests {
    /// Monday, 21 December 2026, 09:30 UTC (15:00 in Kolkata): the injected clock.
    static let now = Date(timeIntervalSince1970: 1_797_845_400)
    static let utc = TimeZone.gmt
    static let kolkata = TimeZone(identifier: "Asia/Kolkata") ?? .gmt
    static let india = Locale(identifier: "en_IN")
    static let ended = Text(verbatim: "Return window closed")

    /// The Gregorian calendar, counting days in `zone`.
    static func calendar(in zone: TimeZone = utc) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        return calendar
    }

    @Test("The clock stays the default, and has no words of the kit's: the system's timer writes it")
    func clock() {
        #expect(CountdownText.Style.allCases == [.clock, .minutes, .days])
        let end = Self.now.addingTimeInterval(8_130)
        let calendar = Self.calendar()
        #expect(CountdownWords(.clock, now: Self.now, end: end, calendar: calendar) == nil)
        let clock = CountdownSpeech.accessibility(
            .clock,
            now: Self.now,
            end: end,
            endedText: Self.ended,
            calendar: calendar
        )
        #expect(
            clock == CountdownSpeech.accessibility(now: Self.now, end: end, endedText: Self.ended),
            "VoiceOver reads the clock as it always has"
        )
    }

    @Test("In minutes, the time left rounds up to the minute, so it never shows none while some is left", arguments: [
        (12_000.0, 12_000.0),
        (12_009, 12_060),
        (61, 120),
        (1, 60),
        (0, 0),
        (-30, 0)
    ])
    func minutesLeft(secondsLeft: TimeInterval, shown: TimeInterval) {
        let end = Self.now.addingTimeInterval(secondsLeft)
        #expect(CountdownWords.minutesLeft(now: Self.now, end: end) == .seconds(shown))
    }

    @Test("In minutes, the system's short words show and its full ones are read, for the same time", arguments: [
        (12_000.0, "3 hrs, 20 min", "3 hours, 20 minutes"),
        (1_200, "20 min", "20 minutes"),
        (93_660, "26 hrs, 1 min", "26 hours, 1 minute")
    ])
    func minutes(secondsLeft: TimeInterval, shown: String, spoken: String) throws {
        let end = Self.now.addingTimeInterval(secondsLeft)
        let words = try #require(CountdownWords(.minutes, now: Self.now, end: end, calendar: Self.calendar()))
        #expect(words.shown.string(in: Self.india) == shown)
        #expect(words.spoken.string(in: Self.india) == spoken)
    }

    @Test("In days, it says today, tomorrow or in how many, by the days the calendar counts, not by hours", arguments: [
        (1_797_890_400.0, "today"),
        (1_797_901_200, "tomorrow"),
        (1_797_969_600, "tomorrow"),
        (1_798_246_800, "in 5 days"),
        (1_798_326_000, "in 5 days")
    ])
    func days(end: TimeInterval, shown: String) throws {
        let end = Date(timeIntervalSince1970: end)
        let words = try #require(CountdownWords(.days, now: Self.now, end: end, calendar: Self.calendar()))
        #expect(words.shown.string(in: Self.india) == shown)
        #expect(words.spoken == words.shown, "VoiceOver reads what shows")
    }

    @Test("Days are counted where they're shown, in the system's words in the reader's language")
    func daysWhereShown() throws {
        let now = Date(timeIntervalSince1970: 1_797_883_200)
        let end = Date(timeIntervalSince1970: 1_797_933_600)
        let kolkata = try #require(CountdownWords(.days, now: now, end: end, calendar: Self.calendar(in: Self.kolkata)))
        let utc = try #require(CountdownWords(.days, now: now, end: end, calendar: Self.calendar()))
        #expect(kolkata.shown.string(in: Self.india) == "today", "01:30 to 15:30 on the 22nd in Kolkata")
        #expect(utc.shown.string(in: Self.india) == "tomorrow", "20:00 on the 21st to 10:00 on the 22nd in UTC")
        #expect(utc.shown.string(in: Locale(identifier: "ta_IN")) == "நாளை")
    }

    @Test("In days, it updates as each day starts where it's shown, as its warning starts and at the end, then stops")
    func daySchedule() {
        let end = Date(timeIntervalSince1970: 1_798_113_600)
        let step = CountdownText.Style.days.step(calendar: Self.calendar(), timeZone: Self.kolkata)
        let schedule = CountdownSchedule(end: end, step: step, warning: 2 * 86_400)
        let dates = Array(schedule.entries(from: Self.now, mode: .normal))
        #expect(dates == [
            Self.now,
            Date(timeIntervalSince1970: 1_797_877_800),
            Date(timeIntervalSince1970: 1_797_940_800),
            Date(timeIntervalSince1970: 1_797_964_200),
            Date(timeIntervalSince1970: 1_798_050_600),
            end
        ])
        let late = CountdownSchedule(end: Self.now.addingTimeInterval(-10), step: step, warning: 2 * 86_400)
        #expect(Array(late.entries(from: Self.now, mode: .normal)) == [Self.now], "an end that has passed updates once")
    }

    @Test("In minutes, it updates as the clock does: each whole minute counted back from the end, and at the end")
    func minuteSchedule() {
        let end = Self.now.addingTimeInterval(150)
        let step = CountdownText.Style.minutes.step(calendar: Self.calendar(), timeZone: Self.utc)
        let schedule = CountdownSchedule(end: end, step: step, warning: 3_600)
        let dates = Array(schedule.entries(from: Self.now, mode: .normal))
        #expect(dates == [Self.now, end.addingTimeInterval(-120), end.addingTimeInterval(-60), end])
    }

    @Test("VoiceOver calls it Time left and reads the time left as the style shows it; days rarely change")
    func reading() {
        let calendar = Self.calendar()
        let minutes = CountdownSpeech.accessibility(
            .minutes,
            now: Self.now,
            end: Self.now.addingTimeInterval(12_000),
            endedText: Self.ended,
            calendar: calendar
        )
        #expect(minutes.englishLabel == "Time left")
        #expect(minutes.englishValue == "3 hours, 20 minutes")
        #expect(minutes.traits == .updatesFrequently)
        let days = CountdownSpeech.accessibility(
            .days,
            now: Self.now,
            end: Date(timeIntervalSince1970: 1_798_246_800),
            endedText: Self.ended,
            calendar: calendar
        )
        #expect(days.englishLabel == "Time left")
        #expect(days.englishValue == "in 5 days")
        #expect(days.traits == [], "its words change only as a day starts")
    }

    @Test("Once it's ended, every style reads the app's words, as the clock does",
          arguments: CountdownText.Style.allCases)
    func ended(style: CountdownText.Style) {
        let end = Self.now.addingTimeInterval(-5)
        let reading = CountdownSpeech.accessibility(
            style,
            now: Self.now,
            end: end,
            endedText: Self.ended,
            calendar: Self.calendar()
        )
        #expect(reading == CountdownSpeech.accessibility(now: Self.now, end: end, endedText: Self.ended))
    }

    @Test("Drawn, each style reads what it shows, and draws inside its frame in every theme and both directions",
          arguments: Theme.Family.allCases, ComponentDirection.directions)
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        for style in CountdownText.Style.allCases {
            let end = Self.now.addingTimeInterval(12_000)
            let face = CountdownFace(now: Self.now, end: end, warning: 3_600, endedText: Self.ended, style: style)
                .environment(\.calendar, Self.calendar())
                .environment(\.timeZone, Self.utc)
            let reading = CountdownSpeech.accessibility(
                style,
                now: Self.now,
                end: end,
                endedText: Self.ended,
                calendar: Self.calendar()
            )
            #expect(AppliedAccessibilityReading.values(in: face).contains(reading), "\(style)")
            try ComponentDirection.expectDraws(face, width: 200, height: 40, family: family, direction: direction)
        }
    }

    @Test("In minutes or days, it writes its phase as the clock does, never its words or its end",
          arguments: [CountdownText.Style.minutes, .days])
    func log(style: CountdownText.Style) {
        let log = ComponentLog()
        func countdown(until end: Date) -> some View {
            CountdownText(until: end, endedText: Self.ended, style: style).log(log.log)
        }
        // Hours either side of each phase's edge, so the clock that passes while the test draws never moves one.
        let now = Date.now
        let stage = Stage(countdown(until: now.addingTimeInterval(3 * 60 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(30 * 60)))
        stage.show(countdown(until: now.addingTimeInterval(-60 * 60)))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "appeared phase=running"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=endingSoon"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=ended")
        ])
    }
}
