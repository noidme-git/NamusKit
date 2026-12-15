import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PriceBreakdownTests {
    static let total = Price(amount: 1_240, currencyCode: "INR")
    static let savings = Price(amount: 200, currencyCode: "INR")

    static func lines(_ count: Int) -> [Fact] {
        (0..<count).map { index in
            Fact(id: "line\(index)", label: Text(verbatim: "Fee \(index)"), value: .shown(Text(verbatim: "₹\(index)")))
        }
    }

    @Test("Every line the app passes shows, then the total: the kit adds no line of its own")
    func honest() {
        let applied = AppliedAccessibilityReading.values(
            in: PriceBreakdown(lines: Self.lines(3), total: Self.total, savings: Self.savings)
        )
        #expect(applied.filter { $0 == FactRowLook.accessibility }.count == 4, "three lines and the total")
        #expect(applied.contains(PriceBreakdownLook.savingsAccessibility(Self.savings)))
        let bare = AppliedAccessibilityReading.values(in: PriceBreakdown(lines: [], total: Self.total))
        #expect(bare.filter { $0 == FactRowLook.accessibility }.count == 1, "the total alone")
        #expect(!bare.contains(PriceBreakdownLook.savingsAccessibility(Self.savings)))
    }

    @Test("VoiceOver reads the total by the price's rule, Total, 1,240 Indian rupees, never the symbol drawn")
    func spokenTotal() {
        let applied = AppliedAccessibilityReading.values(in: PriceBreakdown(lines: Self.lines(1), total: Self.total))
        let amount = PriceFormat.amountAccessibility(Self.total)
        #expect(applied.filter { $0 == amount }.count == 1, "the total's amount, read in words inside its row")
        let total = String(localized: PriceBreakdownLook.totalWords)
        #expect("\(total), \(amount.englishLabel ?? "")" == "Total, 1,240 Indian rupees")
    }

    @Test("Hiding and showing the details is written at info, with whether they show; never a line or an amount")
    func details() {
        let log = ComponentLog()
        let isExpanded = HeldValue(true)
        let motion = ResolvedTheme(theme: .solid, settings: .standard).motion
        PriceBreakdownLook.toggleDetails(isExpanded.binding, motion: motion, events: PriceBreakdownEvents(log: log.log))
        #expect(!isExpanded.value)
        PriceBreakdownLook.toggleDetails(isExpanded.binding, motion: motion, events: PriceBreakdownEvents(log: log.log))
        #expect(isExpanded.value)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "detailsToggled isExpanded=false"),
            LogCoverageTests.Written(.info, "detailsToggled isExpanded=true")
        ])
    }

    @Test("How many lines it shows is written at debug as it shows, changes and goes")
    func shown() {
        let log = ComponentLog()
        func breakdown(_ count: Int, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                PriceBreakdown(lines: Self.lines(count), total: Self.total)
            }
            .log(log.log)
        }
        let stage = Stage(breakdown(2))
        stage.show(breakdown(3))
        stage.show(breakdown(3, isShown: false))
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "shown lines=2"),
            LogCoverageTests.Written(.debug, "changed lines=3"),
            LogCoverageTests.Written(.debug, "disappeared")
        ])
    }

    @Test("VoiceOver hears the details button's name and what activating it does, and the savings in words")
    func words() throws {
        let shown = PriceBreakdownLook.detailsAccessibility(isExpanded: true)
        #expect(AccessibilityWords(shown).hint == "Hides the price details")
        #expect(AccessibilityWords(PriceBreakdownLook.detailsAccessibility(isExpanded: false)).hint
            == "Shows the price details")
        #expect(String(localized: PriceBreakdownLook.detailsWords) == "Price details")
        #expect(String(localized: PriceBreakdownLook.totalWords) == "Total")
        let savings = try #require(AccessibilityWords(PriceBreakdownLook.savingsAccessibility(Self.savings)).label)
        #expect(savings.contains("save") && savings.contains("200") && savings.contains("rupees"), "\(savings)")
        let applied = AppliedAccessibilityReading.values(in: PriceBreakdown(lines: Self.lines(1), total: Self.total))
        #expect(applied.contains(shown), "the details show at first: every fee is seen")
    }

    @Test(
        "Its lines' labels and the details' title start at the leading edge, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let lines = [Fact(id: "fee", label: ComponentDirection.probe(ComponentDirection.red), value: .concealed)]
        let breakdown = PriceBreakdown(lines: lines, total: Self.total)
            .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: breakdown,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A line whose value is as long as its label shows whole in each script, a FactRow limit at the default size",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scriptsLongValue(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try withKnownIssue("""
            FactRow's limit: at its ideal width, its side-by-side layout offers the value half the width, and a \
            value as long as the label wraps inside the row's one-line frame
            """) {
            try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
                PriceBreakdown(lines: [Fact(id: "fee", label: label, value: .shown(label))], total: Self.total)
            }
        } when: {
            textSize == .large
        }
    }

    @Test(
        "A line in each script shows whole, and the total and savings in the script's digits, inside the breakdown",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        // A short value, as FactRow's own test draws it: how a row splits its width between a label and a longer
        // value is FactRow's.
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { label in
            PriceBreakdown(
                lines: [Fact(id: "fee", label: label, value: .shown(Text(verbatim: sample.label)))],
                total: Self.total
            )
        }
        try ComponentScripts.expectNativeDigits(
            PriceBreakdown(lines: [], total: Self.total, savings: Self.savings),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its padding, its rows' spacing and the savings' tone come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PriceBreakdownMetrics(PriceBreakdownTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.rowSpacing == theme.spacing.small)
        #expect(PriceBreakdownTokens().resolvedSavingsTone == .success)
        let custom = PriceBreakdownMetrics(PriceBreakdownTokens(padding: 6, rowSpacing: 3), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.rowSpacing == TokenSafety.length((3 * theme.density.scale).rounded()))
        #expect(PriceBreakdownTokens(savingsTone: .accent).resolvedSavingsTone == .accent)
    }
}
