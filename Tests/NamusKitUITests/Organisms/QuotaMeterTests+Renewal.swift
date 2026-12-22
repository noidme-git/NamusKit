import Foundation
import SwiftUI
import Testing
@testable import NamusKitUI

/// The line under a meter about its renewal or its end: the day it renews, "Renews on 5 Jan", while that's more than a
/// day away; a clock in its last day; and "Valid till 5 Jan" where the allowance ends first, such as a package's last
/// day. A monthly allowance read "719:59:59", a clock to the second a month long.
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

    @Test("The line says the day it renews while that's over a day away, a clock in its last day, else when it ends")
    func renewalLine() {
        let day: TimeInterval = 86_400
        let month = Self.now.addingTimeInterval(30 * day)
        let soon = Self.now.addingTimeInterval(23 * 3_600)
        let past = Self.now.addingTimeInterval(-1)
        let end = Self.now.addingTimeInterval(10 * day)
        #expect(QuotaMeterLook.renewalLine(renewal: month, end: nil, at: Self.now) == .renewsOn(month))
        #expect(QuotaMeterLook.renewalLine(renewal: soon, end: nil, at: Self.now) == .renewsIn(soon))
        #expect(QuotaMeterLook.renewalLine(renewal: past, end: nil, at: Self.now) == .renewsIn(past), "then Renewing")
        #expect(QuotaMeterLook.renewalLine(renewal: nil, end: end, at: Self.now) == .validTill(end))
        #expect(QuotaMeterLook.renewalLine(renewal: month, end: end, at: Self.now) == .validTill(end), "ends first")
        #expect(QuotaMeterLook.renewalLine(renewal: end, end: month, at: Self.now) == .renewsOn(end), "renews first")
        #expect(QuotaMeterLook.renewalLine(renewal: end, end: end, at: Self.now) == .validTill(end), "it ends then")
        #expect(QuotaMeterLook.renewalLine(renewal: nil, end: nil, at: Self.now) == nil)
        let exactlyADay = Self.now.addingTimeInterval(day)
        #expect(QuotaMeterLook.renewalLine(renewal: exactlyADay, end: nil, at: Self.now) == .renewsIn(exactlyADay))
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
