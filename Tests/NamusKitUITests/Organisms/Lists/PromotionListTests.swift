import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PromotionListTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = PromotionListLook

    /// A bank card offer in use, a coupon with a code and terms, and a coupon the order isn't big enough for yet.
    static let offers = [
        Promotion(
            id: "bank",
            title: Text(verbatim: "10% off with select bank cards"),
            detail: Text(verbatim: "Up to ₹1,500 on orders over ₹5,000"),
            status: .applied
        ),
        Promotion(
            id: "save-100",
            title: Text(verbatim: "₹100 off your first order"),
            code: "FIRST100",
            terms: Text(verbatim: "Valid once for each account, until 31 December.")
        ),
        Promotion(
            id: "save-200",
            title: Text(verbatim: "₹200 off orders over ₹999"),
            code: "SAVE200",
            status: .ineligible(reason: Text(verbatim: "Add ₹200 more to use this coupon"), progress: 0.8)
        )
    ]

    @Test("Collapsed, it shows the first offers and counts the rest; without a count, or with room, it shows them all")
    func collapsed() {
        let offers = Self.offers
        #expect(Look.shown(offers, collapsedCount: 2, isShowingAll: false).map(\.id) == ["bank", "save-100"])
        #expect(Look.hiddenCount(offers, collapsedCount: 2, isShowingAll: false) == 1)
        #expect(Look.shown(offers, collapsedCount: 2, isShowingAll: true).count == 3)
        #expect(Look.hiddenCount(offers, collapsedCount: nil, isShowingAll: false) == 0)
        #expect(Look.hiddenCount(offers, collapsedCount: 5, isShowingAll: false) == 0)
        #expect(Look.hiddenCount(offers, collapsedCount: -1, isShowingAll: false) == 3, "none shown, not fewer")
        #expect(Look.firstRevealed(offers, collapsedCount: 2) == "save-200", "VoiceOver moves there as Show all goes")
        #expect(Look.firstRevealed(offers, collapsedCount: 3) == nil)
    }

    @Test("Show all reveals the rest, written at info with how many it revealed; never an offer")
    func showAll() {
        let log = ComponentLog()
        let isShowingAll = HeldValue(false)
        Look.showAll(
            isShowingAll.binding,
            revealing: 1,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: PromotionListEvents(log: log.log)
        )
        #expect(isShowingAll.value)
        #expect(log.written == [Written(.info, "expanded revealing=1")])
    }

    @Test("View terms shows an offer's terms, written at info with the offer's place; never its words or identifier")
    func terms() {
        let log = ComponentLog()
        let opened = HeldValue<Set<Promotion.ID>>([])
        Look.openTerms(
            of: "save-100",
            in: Self.offers,
            opened: opened.binding,
            motion: ResolvedTheme(theme: .solid, settings: .standard).motion,
            events: PromotionListEvents(log: log.log)
        )
        #expect(opened.value == ["save-100"])
        #expect(log.written == [Written(.info, "termsOpened index=1")])
        #expect(Look.offersTerms(Self.offers[1], opened: []), "terms not shown yet: View terms")
        #expect(!Look.offersTerms(Self.offers[1], opened: ["save-100"]), "shown: the button goes")
        #expect(!Look.offersTerms(Self.offers[0], opened: []), "no terms: no button")
    }

    @Test("What an offer says of its status: Applied in a badge, the app's reason, or nothing while it applies")
    func status() {
        #expect(Look.status(of: .applicable) == .nothing)
        #expect(Look.status(of: .applied) == .applied)
        #expect(Look.status(of: .ineligible(reason: Text(verbatim: "Add more"), progress: 0.5)) == .threshold(0.5))
        #expect(Look.status(of: .ineligible(reason: Text(verbatim: "Add more"))) == .reason)
        #expect(Look.status(of: .ineligible(reason: Text(verbatim: "Add more"), progress: 7)) == .threshold(1))
    }

    @Test("Its words: View terms, and the kit's Show all and Applied, each with one owner")
    func words() {
        #expect(String(localized: Look.viewTermsWords) == "View terms")
        #expect(String(localized: KitWords.showAll) == "Show all")
        #expect(String(localized: KitWords.applied) == "Applied")
    }

    @Test("VoiceOver reads each offer as one element, then its code as a button that copies; then View terms")
    func accessibility() {
        let collapsed = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: Self.offers, collapsedCount: 2).frame(width: 360)
        )
        #expect(collapsed.filter { $0 == Look.offerAccessibility }.count == 2)
        #expect(collapsed.contains(ButtonChromeLook.labelAccessibility), "the header's Show all, and View terms")
        let whole = AppliedAccessibilityReading.values(
            in: PromotionList(String("Offers"), promotions: Self.offers, collapsedCount: nil).frame(width: 360)
        )
        #expect(whole.filter { $0 == Look.offerAccessibility }.count == 3)
    }

    @Test("The space around its offers and between them comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = PromotionListMetrics(PromotionListTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.rowSpacing == theme.spacing.small)
        let custom = PromotionListMetrics(PromotionListTokens(padding: 4, rowSpacing: 2), in: theme)
        #expect(custom.padding == (4 * theme.density.scale).rounded())
        #expect(custom.rowSpacing == (2 * theme.density.scale).rounded())
        let overridden = PromotionListTokens(padding: 4).overridden(by: PromotionListTokens(rowSpacing: 1))
        #expect(overridden == PromotionListTokens(padding: 4, rowSpacing: 1))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            PromotionList(String("Offers"), promotions: Self.offers).frame(width: 360).padding(20),
            width: 400,
            height: 600,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            PromotionList(String("Offers"), promotions: Self.offers, collapsedCount: nil),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
