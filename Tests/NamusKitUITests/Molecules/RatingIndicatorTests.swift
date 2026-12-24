import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RatingIndicatorTests {
    static let rated = RatingSummary(average: 4.3, count: 1_204)

    @Test("The full style fills a star for each whole point and part of the next; the compact style shows one star")
    func fills() throws {
        let full = RatingIndicatorLook.fills(Self.rated, style: .full)
        #expect(full.count == 5)
        #expect(full.prefix(4).allSatisfy { $0 == 1 })
        let last = try #require(full.last)
        #expect(last > 0 && last < 1)
        #expect(RatingIndicatorLook.fills(Self.rated, style: .compact) == [1])
        #expect(RatingIndicatorLook.fills(RatingSummary(average: 7, count: 3, maximum: 10), style: .full).count == 10)
    }

    @Test("VoiceOver reads the average out of the most, then how many rated it; nothing rated reads No ratings yet")
    func words() {
        let rated = AccessibilityWords(RatingIndicatorLook.accessibility(Self.rated))
        #expect(rated.label == "Rated 4.3 out of 5")
        #expect(rated.value == "1,204 ratings")
        let one = AccessibilityWords(RatingIndicatorLook.accessibility(RatingSummary(average: 5, count: 1)))
        #expect(one.label == "Rated 5.0 out of 5")
        #expect(one.value == "1 rating")
        let none = AccessibilityWords(RatingIndicatorLook.accessibility(RatingSummary(average: 0, count: 0)))
        #expect(none.label == "No ratings yet")
        #expect(none.value == nil)
        #expect(RatingIndicatorLook.accessibility(Self.rated).element == .ignoringParts)
    }

    @Test(
        "As drawn, the stars, average and count are one element with those words",
        arguments: RatingIndicator.Style.allCases
    )
    func drawn(style: RatingIndicator.Style) {
        let applied = AppliedAccessibilityReading.values(in: RatingIndicator(Self.rated, style: style))
        #expect(applied.contains(RatingIndicatorLook.accessibility(Self.rated, style: style)))
    }

    @Test("The symbols style draws one person's rating: the symbols alone, read as a whole number where it is one")
    func symbols() {
        let one = RatingSummary(average: 4, count: 1)
        #expect(RatingIndicatorLook.fills(one, style: .symbols) == [1, 1, 1, 1, 0])
        let full = RatingIndicatorLook.fills(Self.rated, style: .full)
        #expect(RatingIndicatorLook.fills(Self.rated, style: .symbols) == full)
        let words = AccessibilityWords(RatingIndicatorLook.accessibility(one, style: .symbols))
        #expect(words.label == "Rated 4 out of 5")
        #expect(words.value == nil)
        let half = RatingSummary(average: 3.5, count: 2)
        let halfWords = AccessibilityWords(RatingIndicatorLook.accessibility(half, style: .symbols))
        #expect(halfWords.label == "Rated 3.5 out of 5")
        // Before anyone has rated, it says so, as the other styles do.
        let none = RatingSummary(average: 0, count: 0)
        #expect(AccessibilityWords(RatingIndicatorLook.accessibility(none, style: .symbols)).label == "No ratings yet")
        // The styles that show the numbers read as they always have.
        let compact = RatingIndicatorLook.accessibility(Self.rated, style: .compact)
        #expect(compact == RatingIndicatorLook.accessibility(Self.rated))
    }

    @Test(
        "How many rated, for one and for five, reads in each language's form for that count",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 rating", five: "5 ratings"),
            PluralWordsTests.Reading(language: "hi", one: "1 रेटिंग", five: "5 रेटिंग"),
            PluralWordsTests.Reading(language: "ta", one: "1 மதிப்பீடு", five: "5 மதிப்பீடுகள்"),
            PluralWordsTests.Reading(language: "te", one: "1 రేటింగ్", five: "5 రేటింగ్\u{200C}లు")
        ]
    )
    func countPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(RatingIndicatorLook.countWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(RatingIndicatorLook.countWords(5), in: locale) == reading.five)
    }

    @Test(
        "The stars lead: on the left left to right and on the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let star = family.theme.palette(for: .light).warning.text
        try ComponentDirection.expect(
            star,
            isLeading: true,
            in: RatingIndicator(Self.rated),
            family: family,
            direction: direction
        )
    }

    @Test(
        "Each style with numbers draws them in each script's digits inside a narrow phone, and the rest fits",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // On a narrow phone, so a rating that kept its parts side by side at the accessibility sizes overflows.
        for style in RatingIndicator.Style.allCases where style != .symbols {
            try ComponentScripts.expectNativeDigits(
                RatingIndicator(Self.rated, style: style),
                sample: sample,
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
        // The symbols style draws no numbers: its symbols stay inside.
        try ComponentScripts.expectInside(
            RatingIndicator(Self.rated, style: .symbols),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
        try ComponentScripts.expectInside(
            RatingIndicator(RatingSummary(average: 0, count: 0)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    /// A ten-step scale's symbols kept to one line wherever they were drawn, so at the accessibility sizes, or in a
    /// narrow space, they drew past the view's edges.
    @Test("Alone on their line, a ten-step scale's symbols wrap where they run out of room, rather than draw past it")
    func tenStepsWrap() throws {
        #expect(RatingIndicatorLook.symbolsWrap(.symbols, stacksContent: false))
        #expect(RatingIndicatorLook.symbolsWrap(.full, stacksContent: true))
        // Beside the numbers, on their baseline, the symbols keep to one line.
        #expect(!RatingIndicatorLook.symbolsWrap(.full, stacksContent: false))
        // Narrower than ten symbols at any text size, on the Mac and on a phone.
        let outOfTen = RatingSummary(average: 9, count: 1, maximum: 10)
        try ComponentScripts.expectInside(RatingIndicator(outOfTen, style: .symbols), textSize: .large, width: 100)
        try ComponentScripts.expectInside(RatingIndicator(outOfTen), textSize: .accessibility5, width: 100)
    }

    @Test("Its symbol, tone and spacing come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = RatingIndicatorMetrics(RatingIndicatorTokens(), in: theme)
        #expect(standard.systemImage == "star")
        #expect(standard.symbolTone == .warning)
        #expect(standard.spacing == theme.spacing.xSmall)
        let custom = RatingIndicatorMetrics(RatingIndicatorTokens(systemImage: "heart", symbolTone: .danger), in: theme)
        #expect(custom.systemImage == "heart")
        #expect(custom.symbolTone == .danger)
    }
}
