import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The footnote and the sponsored mark.
@MainActor
struct CommonMoleculeTests {
    // MARK: - Footnote

    @Test("Learn more is written at info and shows the sheet; the sheet is written at notice as it shows and goes")
    func footnoteLearnMore() {
        let log = ComponentLog()
        let isShowingMore = HeldValue(false)
        FootnoteLook.learnMore(isShowingMore.binding, events: FootnoteEvents(log: log.log))
        #expect(isShowingMore.value)
        func sheet(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FootnoteSheet(explanation: Text(verbatim: "The whole story"), isPresented: isShowingMore.binding)
            }
            .log(log.log)
        }
        let stage = Stage(sheet(isShown: true))
        stage.show(sheet(isShown: false))
        #expect(log.written == [
            LogCoverageTests.Written(.info, "learnMoreTapped"),
            LogCoverageTests.Written(.notice, "sheetShown"),
            LogCoverageTests.Written(.notice, "sheetDismissed")
        ])
    }

    @Test("It reads Learn more, its sheet Done: buttons with the focus ring that take taps over the minimum")
    func footnoteWords() {
        #expect(String(localized: FootnoteLook.learnMore) == "Learn more")
        #expect(String(localized: FootnoteLook.done) == "Done")
        let footnote = Footnote(String("Changes apply to new messages."), learnMore: Text(verbatim: "All of it"))
        #expect(AppliedAccessibilityReading.values(in: footnote).contains(ButtonChromeLook.labelAccessibility))
        let sheet = FootnoteSheet(explanation: Text(verbatim: "All of it"), isPresented: .constant(true))
        #expect(AppliedAccessibilityReading.values(in: sheet).contains(ButtonChromeLook.labelAccessibility))
    }

    @Test(
        "A footnote's words lead: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func footnoteRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let footnote = Footnote(ComponentDirection.probe(ComponentDirection.red), learnMore: Text(verbatim: "More"))
            .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: footnote,
            family: family,
            direction: direction
        )
    }

    @Test("A footnote's tokens set its role and the space before its button, over the theme's")
    func footnoteTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(FootnoteTokens().resolvedTextRole == .footnote)
        #expect(FootnoteTokens().spacing(in: theme) == theme.spacing.xSmall)
        let custom = FootnoteTokens().overridden(by: FootnoteTokens(textRole: .secondary))
        #expect(custom.resolvedTextRole == .secondary)
        #expect(Theme.Components().names(differingFrom: Theme.Components(footnote: custom)) == ["footnote"])
    }

    // MARK: - Sponsored mark

    @Test("The mark reads Sponsored; its button Why am I seeing this ad?, also Why this ad to Voice Control")
    func sponsoredWords() {
        #expect(String(localized: SponsoredMarkLook.sponsored) == "Sponsored")
        let mark = SponsoredMark {}
        let applied = AppliedAccessibilityReading.values(in: mark)
        let button = applied.first { !$0.inputLabels.isEmpty }
        #expect(button.map(AccessibilityWords.init)?.label == "Why am I seeing this ad?")
        #expect(button?.inputLabels.compactMap(\.spokenEnglish) == ["Why am I seeing this ad?", "Why this ad"])
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(CaptionLabelStyle.accessibility))
    }

    @Test("Without an explanation the mark has no button")
    func sponsoredPlain() {
        let applied = AppliedAccessibilityReading.values(in: SponsoredMark())
        #expect(!applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.allSatisfy { $0.inputLabels.isEmpty })
    }

    @Test("A tap on why is written at info, then runs the app's explanation")
    func sponsoredExplain() {
        let log = ComponentLog()
        var explained = 0
        SponsoredMarkLook.explain({ explained += 1 }, events: SponsoredMarkEvents(log: log.log))
        #expect(explained == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "explainTapped")])
    }

    @Test(
        "The mark and its button draw inside it in both directions, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func sponsoredRightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            SponsoredMark {},
            width: 280,
            height: 48,
            family: family,
            direction: direction
        )
    }

    @Test("The mark's tokens set its tone and the space before its button, over the theme's")
    func sponsoredTokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(SponsoredMarkTokens().tone == nil, "the caption's own colour")
        #expect(SponsoredMarkTokens().spacing(in: theme) == theme.spacing.xxSmall)
        let custom = SponsoredMarkTokens().overridden(by: SponsoredMarkTokens(tone: .warning))
        #expect(custom.tone == .warning)
        #expect(Theme.Components().names(differingFrom: Theme.Components(sponsoredMark: custom)) == ["sponsoredMark"])
    }
}
