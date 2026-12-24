import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The statuses still to come, "Coming soon" and "Pre-order": their words, the day under them where the app knows it,
/// written as the kit writes a date, and what VoiceOver reads of them: the full day, whenever it's read.
extension StockStatusTextTests {
    /// Friday, 1 January 2027, 12:00 UTC: a moment in the year of ``StockStatusTests/day``.
    static let sameYear = Date(timeIntervalSince1970: 1_798_804_800)
    /// Monday, 21 December 2026, 12:00 UTC: a moment in the year before it.
    static let yearBefore = Date(timeIntervalSince1970: 1_797_854_400)
    static let india = Locale(identifier: "en_IN")
    static let utc = TimeZone.gmt
    static let calendar = Calendar(identifier: .gregorian)

    @Test("Their words are the kit's own, Coming soon and Pre-order, with a day or without one")
    func stillToComeWords() {
        let phrases: [(StockPhrase, String)] = [
            (.comingSoon(nil), "Coming soon"), (.comingSoon(StockStatusTests.day), "Coming soon"),
            (.preOrder(nil), "Pre-order"), (.preOrder(StockStatusTests.day), "Pre-order")
        ]
        for (phrase, words) in phrases {
            #expect(ViewAccessibility.Words.kit(phrase.words).english == words)
        }
    }

    @Test("The day shows on a line under the words, short, with its year only where it isn't the year it's shown in",
          arguments: [
              (StockPhrase.comingSoon(StockStatusTests.day), StockStatusTextTests.sameYear, "3 Jan"),
              (.comingSoon(StockStatusTests.day), StockStatusTextTests.yearBefore, "3 Jan 2027"),
              (.preOrder(StockStatusTests.day), StockStatusTextTests.sameYear, "Ships 3 Jan"),
              (.preOrder(StockStatusTests.day), StockStatusTextTests.yearBefore, "Ships 3 Jan 2027")
          ])
    func dateLine(phrase: StockPhrase, now: Date, line: String) {
        #expect(Self.dateLine(of: phrase, at: now)?.english == line)
    }

    @Test("A phrase with no day has no line under its words", arguments: [
        StockPhrase.comingSoon(nil), .preOrder(nil), .inStock, .onlyLeft(3), .outOfStock, .unavailableHere
    ])
    func noDateLine(phrase: StockPhrase) {
        #expect(Self.dateLine(of: phrase, at: Self.sameYear) == nil)
    }

    @Test("A day is counted where it shows: 3 January at 22:00 UTC is already the 4th in India, on screen and spoken")
    @MainActor
    func dayWhereShown() throws {
        let kolkata = try #require(TimeZone(identifier: "Asia/Kolkata"))
        let phrase = StockPhrase.preOrder(StockStatusTests.day.addingTimeInterval(10 * 3_600))
        let line = phrase.dateLine(now: Self.sameYear, calendar: Self.calendar, timeZone: kolkata, locale: Self.india)
        #expect(line?.english == "Ships 4 Jan")
        let spoken = phrase.accessibility(calendar: Self.calendar, timeZone: kolkata, locale: Self.india)
        #expect(spoken.spokenGivenLabel == "Pre-order, Ships Monday, 4 January 2027")
    }

    @Test("VoiceOver reads the words, then the full day with its weekday and year, whenever it's read", arguments: [
        (StockPhrase.comingSoon(StockStatusTests.day), "Coming soon, Sunday, 3 January 2027"),
        (.preOrder(StockStatusTests.day), "Pre-order, Ships Sunday, 3 January 2027")
    ])
    @MainActor
    func spokenDay(phrase: StockPhrase, words: String) {
        #expect(Self.accessibility(of: phrase).spokenGivenLabel == words)
    }

    @Test("Without a day, VoiceOver reads the words alone, as they show", arguments: [
        (StockPhrase.comingSoon(nil), "Coming soon"), (.preOrder(nil), "Pre-order"), (.onlyLeft(3), "Only 3 left"),
        (.inStock, "In stock"), (.outOfStock, "Out of stock"), (.unavailableHere, "Not available here")
    ])
    func spokenWords(phrase: StockPhrase, words: String) {
        #expect(Self.accessibility(of: phrase).englishLabel == words)
    }

    /// A view whose element changed kind as its status changed would change structure while it shows.
    @Test("Every phrase is one element read by its words, so a status that changes while it shows keeps its structure")
    @MainActor
    func oneStructure() {
        let phrases: [StockPhrase] = [
            .inStock, .onlyLeft(3), .outOfStock, .unavailableHere, .comingSoon(nil), .comingSoon(StockStatusTests.day),
            .preOrder(nil), .preOrder(StockStatusTests.day)
        ]
        let first = AccessibilityStructure(Self.accessibility(of: .inStock))
        for phrase in phrases {
            #expect(AccessibilityStructure(Self.accessibility(of: phrase)) == first, "\(phrase)")
            #expect(Self.accessibility(of: phrase).element == .ignoringParts, "\(phrase)")
        }
    }

    @Test("Drawn, a pre-order applies its reading: its words and its full day, read as one")
    @MainActor
    func drawnReading() {
        let phrase = StockPhrase.preOrder(StockStatusTests.day)
        let applied = AppliedAccessibilityReading.values(
            in: Self.shown(StockStatusText(.preOrder(shipsOn: StockStatusTests.day)))
        )
        #expect(applied.map(AccessibilityStructure.init) == [AccessibilityStructure(Self.accessibility(of: phrase))])
        #expect(applied.first?.spokenGivenLabel == "Pre-order, Ships Sunday, 3 January 2027")
    }

    /// "Pre-order" is shorter than the day's line, so its other edge falls short of the day's.
    @Test("Its words and its day line up at the leading edge: the right, right to left",
          arguments: ComponentDirection.directions)
    @MainActor
    func leadingEdge(direction: LayoutDirection) throws {
        let pixels = try ComponentDirection.draw(
            Self.shown(StockStatusText(.preOrder(shipsOn: StockStatusTests.day))),
            in: .glass,
            direction: direction
        )
        let lines = Self.lines(in: pixels)
        try #require(lines.count == 2, "it draws two lines, apart")
        let isLeftToRight = direction == .leftToRight
        let leading = lines.map { isLeftToRight ? $0.lowerBound : $0.upperBound }
        let trailing = lines.map { isLeftToRight ? $0.upperBound : $0.lowerBound }
        #expect(abs(leading[0] - leading[1]) <= PartPlacement.textTolerance, "\(lines)")
        #expect(abs(trailing[0] - trailing[1]) > PartPlacement.textTolerance, "\(lines)")
    }

    /// `view` read in English in India, on the Gregorian calendar, in UTC.
    private static func shown(_ view: some View) -> some View {
        view
            .environment(\.locale, india)
            .environment(\.calendar, calendar)
            .environment(\.timeZone, utc)
    }

    /// What VoiceOver gets from `phrase` in English in India, in UTC.
    private static func accessibility(of phrase: StockPhrase) -> ViewAccessibility {
        phrase.accessibility(calendar: calendar, timeZone: utc, locale: india)
    }

    /// The line under `phrase`'s words at `now`, in English in India, in UTC.
    private static func dateLine(of phrase: StockPhrase, at now: Date) -> ViewAccessibility.Words? {
        phrase.dateLine(now: now, calendar: calendar, timeZone: utc, locale: india)
    }

    /// The columns each line of `pixels` draws over, top first: the runs of rows with something drawn in them,
    /// apart where a row has nothing.
    private static func lines(in pixels: Pixels) -> [ClosedRange<Int>] {
        var lines: [ClosedRange<Int>] = []
        var current: ClosedRange<Int>?
        for row in 0..<pixels.height {
            let columns = (0..<pixels.width).filter { pixels.colour(column: $0, row: row).alpha > 0 }
            if let first = columns.first, let last = columns.last {
                current = min(current?.lowerBound ?? first, first)...max(current?.upperBound ?? last, last)
            } else if let line = current {
                lines.append(line)
                current = nil
            }
        }
        return lines + [current].compactMap(\.self)
    }
}
