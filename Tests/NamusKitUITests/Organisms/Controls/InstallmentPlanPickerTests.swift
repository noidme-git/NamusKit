import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct InstallmentPlanPickerTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = InstallmentPlanPickerLook

    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: "INR")
    }

    /// Three monthly plans the app worked out, the shortest with its interest waived and the longest not open to this
    /// purchase, and a plan paid every 14 days.
    static let plans = [
        InstallmentPlan(
            id: "3-months",
            paymentCount: 3,
            payment: rupees(2_500),
            interest: rupees(0),
            total: rupees(7_500),
            isInterestWaived: true
        ),
        InstallmentPlan(
            id: "6-months",
            paymentCount: 6,
            payment: rupees(1_300),
            interest: rupees(300),
            annualInterestRate: Decimal(string: "0.15"),
            total: rupees(7_800)
        ),
        InstallmentPlan(
            id: "12-months",
            paymentCount: 12,
            payment: rupees(680),
            interest: rupees(660),
            total: rupees(8_160),
            isEligible: false
        ),
        InstallmentPlan(
            id: "pay-in-4",
            paymentCount: 4,
            payment: rupees(1_875),
            interval: DateComponents(day: 14),
            interest: rupees(0),
            total: rupees(7_500)
        )
    ]

    @Test("A monthly plan is named by its months, any other by its payments; each payment by its interval")
    func cadence() {
        #expect(Look.cadence(of: Self.plans[0]) == .monthly)
        #expect(Look.cadence(of: Self.plans[3]) == .every(DateComponents(day: 14)))
        #expect(String(localized: Look.countWords(Self.plans[1])) == "6 months")
        #expect(String(localized: Look.countWords(Self.plans[3])) == "4 payments")
        let english = Locale(identifier: "en_IN")
        #expect(String(localized: Look.paymentWords(Self.plans[1], locale: english)) == "₹1,300 a month")
        #expect(String(localized: Look.paymentWords(Self.plans[3], locale: english)) == "₹1,875 every 14 days")
    }

    /// A month built with a calendar, as `DateComponents(calendar: .current, month: 1)` is, didn't equal a month
    /// built without one, so a monthly plan read "6 payments" and "₹1,300 every 1 month".
    @Test("A month is a month whatever calendar the interval carries, and with its other lengths at zero")
    func cadenceByFields() {
        let english = Locale(identifier: "en_IN")
        var monthly = Self.plans[1]
        monthly.interval = DateComponents(calendar: Calendar(identifier: .gregorian), month: 1)
        #expect(Look.cadence(of: monthly) == .monthly)
        #expect(String(localized: Look.countWords(monthly)) == "6 months")
        #expect(String(localized: Look.paymentWords(monthly, locale: english)) == "₹1,300 a month")
        monthly.interval = DateComponents(year: 0, month: 1, day: 0, weekOfMonth: 0, weekOfYear: 0)
        #expect(Look.cadence(of: monthly) == .monthly, "lengths of zero add nothing")
        monthly.interval = DateComponents(month: 1, day: 3)
        #expect(Look.cadence(of: monthly) == .every(DateComponents(month: 1, day: 3)), "a month and three days")
        monthly.interval = DateComponents(month: 2)
        #expect(Look.cadence(of: monthly) == .every(DateComponents(month: 2)))
    }

    @Test("Its words: No interest on a waived plan, Interest and the yearly rate, and why a plan can't be chosen")
    func words() {
        #expect(String(localized: Look.noInterestWords) == "No interest")
        #expect(String(localized: Look.interestWords) == "Interest")
        #expect(String(localized: Look.ineligibleWords) == "Not available for this purchase")
        #expect(String(localized: PriceBreakdownLook.totalWords) == "Total", "an order's word, one owner")
        let rate = Decimal(string: "0.15") ?? 0
        #expect(String(localized: Look.rateWords(rate, locale: Locale(identifier: "en"))) == "15% a year")
        #expect(Look.shownRate(of: Self.plans[0]) == nil, "a waived plan shows no rate")
        #expect(Look.shownRate(of: Self.plans[1]) == Decimal(string: "0.15"))
    }

    /// A plan the person couldn't choose said "Not available for this purchase" whatever reason the app gave.
    @Test("A plan that can't be chosen says the app's reason where it gives one, else Not available for this purchase")
    func reason() {
        var ineligible = Self.plans[2]
        #expect(Look.reason(for: ineligible) == Text(Look.ineligibleWords))
        ineligible.ineligibleReason = Text(verbatim: "Orders over ₹3,000")
        #expect(Look.reason(for: ineligible) == Text(verbatim: "Orders over ₹3,000"))
        var eligible = Self.plans[1]
        eligible.ineligibleReason = Text(verbatim: "Not on this card")
        #expect(Look.reason(for: eligible) == nil, "a plan that can be chosen shows no reason, whatever it holds")
    }

    /// The picker drew the fixed words under a plan that can't be chosen, so the app's reason never showed.
    @Test("Drawn, the app's reason takes the fixed words' place under a plan that can't be chosen")
    func reasonDrawn() throws {
        func drawn(_ reason: Text?) throws -> Pixels {
            var plans = Self.plans
            plans[2].ineligibleReason = reason
            return try ComponentDirection.draw(
                InstallmentPlanPicker(String("Pay in installments"), plans: plans, selection: .constant(nil))
                    .frame(width: 360),
                in: .solid,
                direction: .leftToRight
            )
        }
        let fixed = try drawn(nil)
        #expect(try drawn(Text(Look.ineligibleWords)) == fixed, "the fixed words, given as the reason, draw the same")
        #expect(try drawn(Text(verbatim: "Orders over ₹3,000")) != fixed, "the app's reason draws in their place")
    }

    @Test("A plan chosen is written at info by how many payments it takes, never its amounts; ineligible ones counted")
    func choose() {
        let log = ComponentLog()
        let events = InstallmentPlanPickerEvents(log: log.log)
        let selection = HeldValue<InstallmentPlan.ID?>(nil)
        Look.choose("6-months", in: Self.plans, selection: selection.binding, events: events)
        #expect(selection.value == "6-months")
        Look.choose("elsewhere", in: Self.plans, selection: selection.binding, events: events)
        #expect(selection.value == "6-months", "an identifier the picker lacks changes nothing")
        #expect(Look.ineligibleCount(in: Self.plans) == 1)
        Look.ineligibleShown(in: Self.plans, events: events)
        Look.ineligibleShown(in: Array(Self.plans.prefix(2)), events: events)
        #expect(log.written == [Written(.info, "planChosen payments=6"), Written(.debug, "ineligibleShown count=1")])
    }

    @Test("Each plan is one of a choice group's rows, a button VoiceOver reads whole; the group named by its title")
    func accessibility() {
        let selection = HeldValue<InstallmentPlan.ID?>("3-months")
        let values = AppliedAccessibilityReading.values(
            in: InstallmentPlanPicker(String("Pay in installments"), plans: Self.plans, selection: selection.binding)
                .frame(width: 360)
        )
        #expect(values.filter { $0.element == .container }.count == 1, "the choice group, named by the title")
        let rows = values.filter { $0 == ChoiceRowLook.accessibility(isSelected: false, index: 1, isTakingTaps: true) }
        #expect(rows.count == 1, "the second plan, a row of its own")
    }

    @Test("The space between a plan's lines comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = InstallmentPlanPickerMetrics(InstallmentPlanPickerTokens(), in: theme)
        #expect(standard.lineSpacing == theme.spacing.xxSmall)
        let custom = InstallmentPlanPickerMetrics(InstallmentPlanPickerTokens(lineSpacing: 4), in: theme)
        #expect(custom.lineSpacing == (4 * theme.density.scale).rounded())
        let overridden = InstallmentPlanPickerTokens(lineSpacing: 4).overridden(by: InstallmentPlanPickerTokens())
        #expect(overridden == InstallmentPlanPickerTokens(lineSpacing: 4))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            InstallmentPlanPicker(String("Pay in installments"), plans: Self.plans, selection: .constant("3-months"))
                .frame(width: 360)
                .padding(20),
            width: 400,
            height: 900,
            family: family,
            direction: direction
        )
    }

    @Test(
        "At the largest text size it stays inside a narrow screen, the app's reason too",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        var plans = Self.plans
        plans[2].ineligibleReason = Text(verbatim: "Only for orders over ₹3,000 paid with a credit card")
        try ComponentScripts.expectInside(
            InstallmentPlanPicker(String("Pay in installments"), plans: plans, selection: .constant(nil)),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
