import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The line under a meter about its renewal or its end: the day it renews, "Renews on 5 Jan", while that's more than a
/// week away; the days left, "Renews in 5 days", in its last week; a clock in its last day; and "Valid till 5 Jan"
/// where the allowance ends first, such as a package's last day. A monthly allowance read "719:59:59", a clock to the
/// second a month long.
extension QuotaMeterTests {
    /// Saturday, 26 December 2026, 17:46:40 in Greenwich.
    static let now = Date(timeIntervalSinceReferenceDate: 820_000_000)
    /// Friday, 1 January 2027, midnight in Greenwich.
    static let newYear = Date(timeIntervalSinceReferenceDate: 820_454_400)
    /// Tuesday, 5 January 2027, midnight in Greenwich.
    static let fifthOfJanuary = Date(timeIntervalSinceReferenceDate: 820_800_000)
    /// Wednesday, 5 January 2028, midnight in Greenwich.
    static let fifthOfJanuaryNextYear = Date(timeIntervalSinceReferenceDate: 852_336_000)
    static let india = Locale(identifier: "en_IN")
    static let calendar = Calendar(identifier: .gregorian)

    /// The line `renewal` and `end` give at ``now``, counted in Greenwich.
    static func line(renewal: Date?, end: Date?) -> QuotaMeterLook.RenewalLine? {
        QuotaMeterLook.renewalLine(renewal: renewal, end: end, at: now, calendar: calendar, timeZone: .gmt)
    }

    @Test("The line says the day it renews while that's over a week away, a clock in its last day, else when it ends")
    func renewalLine() {
        let day: TimeInterval = 86_400
        let month = Self.now.addingTimeInterval(30 * day)
        let soon = Self.now.addingTimeInterval(23 * 3_600)
        let past = Self.now.addingTimeInterval(-1)
        let end = Self.now.addingTimeInterval(10 * day)
        #expect(Self.line(renewal: month, end: nil) == .renewsOn(month))
        #expect(Self.line(renewal: soon, end: nil) == .renewsIn(soon))
        #expect(Self.line(renewal: past, end: nil) == .renewsIn(past), "then Renewing")
        #expect(Self.line(renewal: nil, end: end) == .validTill(end))
        #expect(Self.line(renewal: month, end: end) == .validTill(end), "ends first")
        #expect(Self.line(renewal: end, end: month) == .renewsOn(end), "renews first")
        #expect(Self.line(renewal: end, end: end) == .validTill(end), "it ends then")
        #expect(Self.line(renewal: nil, end: nil) == nil)
        let exactlyADay = Self.now.addingTimeInterval(day)
        #expect(Self.line(renewal: exactlyADay, end: nil) == .renewsIn(exactlyADay))
    }

    /// The days form wasn't built: a renewal five days off showed its date, so people worked out the days themselves
    /// (owner item 39).
    @Test("In its last week the line counts the days to the renewal: its date before that, a clock in its last day")
    func renewalDays() {
        let day: TimeInterval = 86_400
        let eightDays = Self.now.addingTimeInterval(8 * day)
        #expect(Self.line(renewal: eightDays, end: nil) == .renewsOn(eightDays))
        #expect(Self.line(renewal: Self.now.addingTimeInterval(7 * day), end: nil) == .renewsInDays(7))
        #expect(Self.line(renewal: Self.now.addingTimeInterval(2 * day), end: nil) == .renewsInDays(2))
        let lastDay = Self.now.addingTimeInterval(23 * 3_600)
        #expect(Self.line(renewal: lastDay, end: nil) == .renewsIn(lastDay))
        #expect(Self.line(renewal: Self.newYear, end: nil) == .renewsInDays(6), "26 Dec to 1 Jan, in calendar days")
        let endsFirst = Self.now.addingTimeInterval(3 * day)
        #expect(Self.line(renewal: eightDays, end: endsFirst) == .validTill(endsFirst), "an end keeps its day")
    }

    @Test("The days left read the same shown and to VoiceOver: \"Renews in 5 days\"")
    func renewalDaysWords() throws {
        var words = try #require(QuotaMeterLook.shownWords(
            .renewsInDays(5),
            now: Self.now,
            calendar: Self.calendar,
            timeZone: .gmt,
            locale: Self.india
        ))
        words.locale = Self.india
        #expect(String(localized: words) == "Renews in 5 days")
        let reading = QuotaMeterLook.renewalAccessibility(
            .renewsInDays(5),
            calendar: Self.calendar,
            timeZone: .gmt,
            locale: Self.india
        )
        #expect(reading.englishLabel == "Renews in 5 days")
        #expect(reading.value == nil)
    }

    @Test("The day is written as the kit writes a date: with the year only where it isn't this year's")
    func renewalWords() throws {
        func shown(_ line: QuotaMeterLook.RenewalLine, at now: Date) throws -> String {
            var words = try #require(QuotaMeterLook.shownWords(
                line,
                now: now,
                calendar: Self.calendar,
                timeZone: .gmt,
                locale: Self.india
            ))
            words.locale = Self.india
            return String(localized: words)
        }
        #expect(try shown(.renewsOn(Self.fifthOfJanuary), at: Self.newYear) == "Renews on 5 Jan")
        #expect(try shown(.renewsOn(Self.fifthOfJanuaryNextYear), at: Self.newYear) == "Renews on 5 Jan 2028")
        #expect(try shown(.validTill(Self.fifthOfJanuary), at: Self.newYear) == "Valid till 5 Jan")
        #expect(QuotaMeterLook.shownWords(
            .renewsIn(Self.fifthOfJanuary),
            now: Self.newYear,
            calendar: Self.calendar,
            timeZone: .gmt,
            locale: Self.india
        ) == nil, "the clock draws its own words")
        let lastDay = Date(timeIntervalSinceReferenceDate: 820_368_000)
        let style = PromotionListLook.validityStyle(locale: Self.india, calendar: Self.calendar, timeZone: .gmt)
        var validTill = KitWords.validTill(lastDay, style: style)
        validTill.locale = Self.india
        #expect(String(localized: validTill) == "Valid till 31 Dec", "one owner, with an offer's last day")
    }

    @Test("VoiceOver reads the day in full, with its weekday and year; the clock keeps \"Renews in\"")
    func renewalSpoken() {
        func reading(_ line: QuotaMeterLook.RenewalLine) -> ViewAccessibility {
            QuotaMeterLook.renewalAccessibility(line, calendar: Self.calendar, timeZone: .gmt, locale: Self.india)
        }
        #expect(reading(.renewsOn(Self.fifthOfJanuary)).englishLabel == "Renews on Tuesday, 5 January 2027")
        #expect(reading(.validTill(Self.fifthOfJanuary)).englishLabel == "Valid till Tuesday, 5 January 2027")
        #expect(reading(.renewsIn(Self.fifthOfJanuary)).englishLabel == "Renews in")
        #expect(reading(.renewsIn(Self.fifthOfJanuary)).value == nil, "the countdown's time left is its value")
    }

    @Test("Drawn, a meter renewing in a month reads the day it renews, and no clock")
    func drawnMonthAway() {
        let meter = QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: Date.now.addingTimeInterval(30 * 86_400)),
            noun: Text(verbatim: "Highlights")
        )
        let words = AppliedAccessibilityReading.values(in: meter).map(AccessibilityWords.init)
        #expect(words.contains { $0.label?.hasPrefix("Renews on ") == true }, "\(words)")
        #expect(!words.contains { $0.label == "Renews in" }, "no clock a month long")
    }

    @Test("Drawn in its last day, a meter counts down to its renewal")
    func drawnLastDay() {
        let meter = QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: Date.now.addingTimeInterval(4 * 3_600)),
            noun: Text(verbatim: "Highlights")
        )
        let words = AppliedAccessibilityReading.values(in: meter).map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Renews in" })
        #expect(!words.contains { $0.label?.hasPrefix("Renews on ") == true })
    }

    @Test("Drawn in its last week, a meter says the days to its renewal, with no date and no clock")
    func drawnLastWeek() {
        let meter = QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: Date.now.addingTimeInterval(5 * 86_400)),
            noun: Text(verbatim: "Highlights")
        )
        let words = AppliedAccessibilityReading.values(in: meter).map(AccessibilityWords.init)
        #expect(words.contains { $0.label?.hasPrefix("Renews in ") == true && $0.label?.hasSuffix(" days") == true })
        #expect(!words.contains { $0.label?.hasPrefix("Renews on ") == true }, "\(words)")
        #expect(!words.contains { $0.label == "Renews in" })
    }

    @Test("Drawn with only an end, a meter says the last day it's valid, with no clock")
    func drawnEnd() {
        let meter = QuotaMeter(
            .limited(remaining: 2, total: 5, endDate: Date.now.addingTimeInterval(10 * 86_400)),
            noun: Text(verbatim: "Highlights")
        )
        let words = AppliedAccessibilityReading.values(in: meter).map(AccessibilityWords.init)
        #expect(words.contains { $0.label?.hasPrefix("Valid till ") == true }, "\(words)")
        #expect(!words.contains { $0.label == "Renews in" })
    }

    @Test(
        "A meter with a date line draws inside its frame in every theme and both directions",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawsDateLine(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            QuotaMeter(
                .limited(remaining: 3, total: 5, renewalDate: Date.now.addingTimeInterval(30 * 86_400)),
                noun: Text(verbatim: "Highlights")
            ),
            width: 260,
            height: 90,
            family: family,
            direction: direction
        )
    }
}
