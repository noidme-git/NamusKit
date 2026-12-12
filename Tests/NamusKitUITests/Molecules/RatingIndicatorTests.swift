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
        #expect(applied.contains(RatingIndicatorLook.accessibility(Self.rated)))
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
        "Each style draws in each script's digits inside a narrow phone, and No ratings yet fits, at both sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // On a narrow phone, so a rating that kept its parts side by side at the accessibility sizes overflows.
        for style in RatingIndicator.Style.allCases {
            try ComponentScripts.expectNativeDigits(
                RatingIndicator(Self.rated, style: style),
                sample: sample,
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
        try ComponentScripts.expectInside(
            RatingIndicator(RatingSummary(average: 0, count: 0)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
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
