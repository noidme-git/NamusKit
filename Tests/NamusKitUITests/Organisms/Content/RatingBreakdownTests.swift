import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct RatingBreakdownTests {
    static let summary = RatingSummary(
        average: 4.3,
        count: 1_204,
        distribution: [5: 812, 4: 220, 3: 90, 2: 40, 1: 42]
    )

    @Test("A bar for each star level, the highest first; none before anyone has rated")
    func buckets() {
        #expect(RatingBreakdownLook.buckets(Self.summary) == [5, 4, 3, 2, 1])
        #expect(RatingBreakdownLook.buckets(RatingSummary(average: 0, count: 0)) == [])
        #expect(RatingBreakdownLook.buckets(RatingSummary(average: 7, count: 3, maximum: 10)).count == 10)
    }

    @Test("A tap on a bar filters to its stars, and a tap on the bar filtered to clears the filter")
    func filter() {
        let stars = HeldValue<Int?>(nil)
        RatingBreakdownLook.toggleFilter(5, selection: stars.binding)
        #expect(stars.value == 5)
        RatingBreakdownLook.toggleFilter(4, selection: stars.binding)
        #expect(stars.value == 4)
        RatingBreakdownLook.toggleFilter(4, selection: stars.binding)
        #expect(stars.value == nil)
    }

    @Test("Write a review runs the app's action, written at info; the bars' taps are written by each bar")
    func write() {
        let log = ComponentLog()
        var wrote = false
        RatingBreakdownLook.write(events: RatingBreakdownEvents(log: log.log)) { wrote = true }
        #expect(wrote)
        #expect(log.written == [Written(.info, "writeTapped")])
    }

    @Test("VoiceOver reads the average and count, then each bar as a button, selected while it filters")
    func words() {
        #expect(String(localized: RatingBreakdownLook.writeWords) == "Write a review")
        #expect(String(localized: RatingBreakdownLook.starsWords(5)) == "5 stars")
        let view = RatingBreakdown(Self.summary, selection: .constant(4)) {}
        let applied = AppliedAccessibilityReading.values(in: view)
        #expect(applied.contains(RatingIndicatorLook.accessibility(Self.summary)))
        let selected = HistogramRowLook.accessibility(
            title: Text(RatingBreakdownLook.starsWords(4)),
            value: HistogramRowLook.value(
                count: 220,
                noun: RatingBreakdownLook.noun,
                fraction: Self.summary.share(ofRating: 4)
            ),
            isSelected: true,
            isInteractive: true
        )
        #expect(AccessibilityWords(selected).label == "4 stars")
        #expect(applied.contains(selected), "the bar for the stars filtered to reads as selected")
        let unselected = HistogramRowLook.accessibility(
            title: Text(RatingBreakdownLook.starsWords(5)),
            value: HistogramRowLook.value(
                count: 812,
                noun: RatingBreakdownLook.noun,
                fraction: Self.summary.share(ofRating: 5)
            ),
            isSelected: false,
            isInteractive: true
        )
        #expect(applied.contains(unselected), "a bar for other stars reads as a button, not selected")
        #expect(applied.filter { $0.traits.contains(.isSelected) }.count == 1, "one bar filters")
        let empty = AppliedAccessibilityReading.values(
            in: RatingBreakdown(RatingSummary(average: 0, count: 0), selection: .constant(nil))
        )
        #expect(empty.contains(RatingIndicatorLook.accessibility(RatingSummary(average: 0, count: 0))))
        #expect(!empty.contains { $0.traits.contains(.isSelected) })
    }

    @Test(
        "The star words, for one and for five, read in each language",
        .enabled(if: BuiltStrings.areChecked, "Only builds that compile String Catalogs ship translations"),
        arguments: [
            PluralWordsTests.Reading(language: "en", one: "1 star", five: "5 stars"),
            PluralWordsTests.Reading(language: "hi", one: "1 स्टार", five: "5 स्टार"),
            PluralWordsTests.Reading(language: "ta", one: "1 நட்சத்திரம்", five: "5 நட்சத்திரங்கள்"),
            PluralWordsTests.Reading(language: "te", one: "1 నక్షత్రం", five: "5 నక్షత్రాలు")
        ]
    )
    func starPlurals(reading: PluralWordsTests.Reading) throws {
        let locale = try #require(BuiltStrings.languages[reading.language])
        #expect(BuiltStrings.string(RatingBreakdownLook.starsWords(1), in: locale) == reading.one)
        #expect(BuiltStrings.string(RatingBreakdownLook.starsWords(5), in: locale) == reading.five)
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // Drawn narrower than the frame: the themes that raise cards cast a shadow past the card's sides.
        try ComponentDirection.expectDraws(
            RatingBreakdown(Self.summary, selection: .constant(5)) {}.frame(width: 240),
            width: 280,
            height: 420,
            family: family,
            direction: direction
        )
    }

    @Test(
        "Its numbers draw in each script's digits, whole, at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectNativeDigits(
            RatingBreakdown(Self.summary, selection: .constant(nil)) {},
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding and the space between its parts come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(RatingBreakdownTokens().padding(in: theme) == theme.spacing.medium)
        #expect(RatingBreakdownTokens().spacing(in: theme) == theme.spacing.small)
        let custom = RatingBreakdownTokens(padding: 7, spacing: 5)
        #expect(custom.padding(in: theme) == TokenSafety.length((7 * theme.density.scale).rounded()))
        #expect(custom.spacing(in: theme) == TokenSafety.length((5 * theme.density.scale).rounded()))
        let layered = RatingBreakdownTokens(padding: 7).overridden(by: RatingBreakdownTokens(spacing: 5))
        #expect(layered == custom, "an override keeps each value it leaves out")
    }
}
