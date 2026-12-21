import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct MatchBreakdownTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = MatchBreakdownLook

    static let criteria: [MatchBreakdown.Criterion] = [
        .init(id: "age", title: Text(verbatim: "Age"), detail: Text(verbatim: "28 to 32"), match: .matches),
        .init(id: "city", title: Text(verbatim: "City"), detail: Text(verbatim: "Pune"), match: .matches),
        .init(id: "diet", title: Text(verbatim: "Diet"), detail: Text(verbatim: "Vegetarian"), match: .differs),
        .init(id: "smoking", title: Text(verbatim: "Smoking"), match: .unknown)
    ]

    static func breakdown(score: Double? = 0.78) -> some View {
        MatchBreakdown(Text(verbatim: "Your preferences"), score: score, criteria: criteria)
            .frame(width: 340)
    }

    @Test("It counts the criteria that match, of all of them; one not known is never counted as a match")
    func counts() {
        #expect(Look.counts(Self.criteria) == Look.Counts(matching: 2, total: 4))
        #expect(String(localized: Look.countWords(Look.counts(Self.criteria))) == "2 of 4 match")
        #expect(Look.counts([]) == Look.Counts(matching: 0, total: 0))
    }

    @Test("It takes its title as a key, a resource, a string or a text, and draws the same title from each")
    func titles() throws {
        let titled = try [
            MatchBreakdown("Your preferences", criteria: Self.criteria),
            MatchBreakdown(LocalizedStringResource("Your preferences"), criteria: Self.criteria),
            MatchBreakdown(String("Your preferences"), criteria: Self.criteria),
            MatchBreakdown(Text(verbatim: "Your preferences"), criteria: Self.criteria)
        ].map { try ScriptDrawing.draw($0, textSize: .large, width: 340) }
        let other = try ScriptDrawing.draw(
            MatchBreakdown(Text(verbatim: "Their preferences"), criteria: Self.criteria),
            textSize: .large,
            width: 340
        )
        #expect(ScriptDrawing.differ(titled[3], other), "the drawing shows the title")
        for index in titled.indices.dropLast() {
            #expect(ScriptDrawing.differ(titled[index], titled[3]) == false, "initialiser \(index) draws the same")
        }
    }

    @Test("Each criterion says how it matches by its shape, in words to VoiceOver, and in success's colour for a match")
    func marks() {
        let matches = MatchBreakdown.Match.allCases
        #expect(matches == [.matches, .differs, .unknown])
        #expect(matches.map { String(localized: Look.matchWords($0)) } == ["Matches", "Doesn't match", "Not known"])
        #expect(Set(matches.map(Look.symbol)).count == matches.count, "a shape for each")
        #expect(matches.map(Look.coloring) == [.success, .neutral, .neutral], "a difference isn't a failure")
        let age = AccessibilityWords(Look.criterionAccessibility(Self.criteria[0]))
        #expect(age.label == "Age")
        #expect(age.value == "28 to 32, Matches")
        #expect(AccessibilityWords(Look.criterionAccessibility(Self.criteria[3])).value == "Not known")
    }

    @Test("VoiceOver reads each criterion as one element, and the header's score as a percentage, with a hint")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.breakdown())
        for criterion in Self.criteria {
            #expect(applied.contains(Look.criterionAccessibility(criterion)))
        }
        let header = Look.headerAccessibility(score: 0.78, isExpanded: true)
        #expect(applied.contains(header))
        #expect(header.value == PercentReading.spokenValue(0.78), "the ring's own reading: 78 percent")
        #expect(AccessibilityWords(header).hint == "Hides the criteria")
        let hidden = Look.headerAccessibility(score: nil, isExpanded: false)
        #expect(AccessibilityWords(hidden).hint == "Shows the criteria")
        #expect(Look.headerAccessibility(score: nil, isExpanded: true).value == nil, "no score, no percentage")
    }

    @Test("Hiding and showing the criteria is written at info, with whether they show; never a criterion or a count")
    func toggling() {
        let log = ComponentLog()
        let isExpanded = HeldValue(true)
        let motion = ResolvedTheme(theme: .solid, settings: .standard).motion
        let events = MatchBreakdownEvents(log: log.log)
        Look.toggle(isExpanded.binding, motion: motion, events: events)
        #expect(!isExpanded.value)
        Look.toggle(isExpanded.binding, motion: motion, events: events)
        #expect(isExpanded.value)
        #expect(log.written == [
            Written(.info, "criteriaToggled isExpanded=false"),
            Written(.info, "criteriaToggled isExpanded=true")
        ])
        let drawn = ComponentLog()
        _ = Stage(Self.breakdown().log(drawn.log))
        #expect(drawn.written.isEmpty, "drawing it writes nothing")
    }

    @Test(
        "The breakdown draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        // Room round the card for the shadow the elevated family gives it.
        try ComponentDirection.expectDraws(
            Self.breakdown().padding(20),
            width: 380,
            height: 460,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A criterion's title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            MatchBreakdown(Text(verbatim: "Your preferences"), score: 0.5, criteria: [
                .init(id: "one", title: title, detail: Text(verbatim: "28 to 32"), match: .matches)
            ])
        }
    }

    @Test(
        "The ring, the words and every criterion stay inside the card on a narrow phone, up to the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        for score in [0.78, nil] {
            try ComponentScripts.expectInside(
                MatchBreakdown(Text(verbatim: "Your preferences"), score: score, criteria: Self.criteria),
                textSize: textSize,
                width: ComponentScripts.narrowWidth,
                score == nil ? "without a score" : "with a score"
            )
        }
    }
}
