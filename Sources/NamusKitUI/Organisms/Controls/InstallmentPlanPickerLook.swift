import NamusKitCore
import SwiftUI

/// How an installment plan picker names a plan and its payment, what a choice does, and its words.
///
/// Pure value code but ``choose(_:in:selection:events:)`` and ``ineligibleShown(in:events:)``, which write to the log.
enum InstallmentPlanPickerLook {
    /// How often a plan's payments fall.
    enum Cadence: Equatable {
        /// Once a month: the plan is named by its months.
        case monthly
        /// Every `interval`, such as 14 days: the plan is named by its payments.
        case every(DateComponents)
    }

    /// How often `plan`'s payments fall: monthly where its interval is one month and no other length, read field by
    /// field, so an interval that carries a calendar, as `DateComponents(calendar: .current, month: 1)` does, is still
    /// a month.
    static func cadence(of plan: InstallmentPlan) -> Cadence {
        let interval = plan.interval
        let otherLengths = [
            interval.year, interval.weekOfYear, interval.weekOfMonth, interval.day, interval.hour, interval.minute,
            interval.second, interval.nanosecond
        ]
        let isMonthly = interval.month == 1 && otherLengths.allSatisfy { ($0 ?? 0) == 0 }
        return isMonthly ? .monthly : .every(interval)
    }

    /// The plan's name: "6 months" for a monthly plan, else "4 payments".
    static func countWords(_ plan: InstallmentPlan) -> LocalizedStringResource {
        let count = plan.paymentCount
        return switch cadence(of: plan) {
        case .monthly:
            LocalizedStringResource(
                "\(count) months",
                bundle: #bundle,
                comment: "The name of a plan to pay for a purchase in monthly installments, such as 6 months."
            )
        case .every:
            LocalizedStringResource(
                "\(count) payments",
                bundle: #bundle,
                comment: """
                    The name of a plan to pay for a purchase in installments that don't fall monthly, such as 4 \
                    payments, one every 14 days.
                    """
            )
        }
    }

    /// What each payment is and how often: "₹1,300 a month", or "₹1,875 every 14 days", in `locale`.
    static func paymentWords(_ plan: InstallmentPlan, locale: Locale) -> LocalizedStringResource {
        let amount = PriceFormat.shownAmount(of: plan.payment)
        let style = PriceFormat.shownStyle(for: plan.payment).locale(locale)
        var words: LocalizedStringResource
        switch cadence(of: plan) {
        case .monthly:
            words = LocalizedStringResource(
                "\(amount, format: style) a month",
                bundle: #bundle,
                comment: "What each payment of a monthly installment plan is, such as ₹1,250 a month."
            )
        case .every(let interval):
            words = LocalizedStringResource(
                "\(amount, format: style) every \(intervalWords(interval, locale: locale))",
                bundle: #bundle,
                comment: """
                    What each payment of an installment plan is and how often it falls, such as ₹25 every 14 days. \
                    The second value is the interval, written as the language writes one.
                    """
            )
        }
        words.locale = locale
        return words
    }

    /// The interval between payments in words, such as "14 days" or "2 months", in `locale`: in the days, months or
    /// years the app gave, so 14 days never reads as 2 weeks.
    static func intervalWords(_ interval: DateComponents, locale: Locale) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar(identifier: .gregorian)
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.unitsStyle = .full
        formatter.allowedUnits = [.year, .month, .day]
        return formatter.string(from: interval) ?? ""
    }

    /// The yearly interest rate a plan shows: none where its interest is waived, or the app gives none.
    static func shownRate(of plan: InstallmentPlan) -> Decimal? {
        plan.isInterestWaived ? nil : plan.annualInterestRate
    }

    /// "15% a year": a plan's yearly interest rate, given as a fraction, in `locale`.
    static func rateWords(_ rate: Decimal, locale: Locale) -> LocalizedStringResource {
        var words = LocalizedStringResource(
            "\(rate, format: .percent.locale(locale)) a year",
            bundle: #bundle,
            comment: "The yearly interest rate of a plan to pay in installments, such as 15% a year."
        )
        words.locale = locale
        return words
    }

    /// Why `plan` can't be chosen, shown under it and read after it: the app's reason, or "Not available for this
    /// purchase" where it gives none; nil for a plan that can be chosen, whatever reason it holds.
    static func reason(for plan: InstallmentPlan) -> Text? {
        guard !plan.isEligible else { return nil }
        return plan.ineligibleReason ?? Text(ineligibleWords)
    }

    /// How many of `plans` the person can't choose.
    static func ineligibleCount(in plans: [InstallmentPlan]) -> Int {
        plans.count { !$0.isEligible }
    }

    /// Writes to `events` how many of `plans` show as not to be chosen, where any do.
    static func ineligibleShown(in plans: [InstallmentPlan], events: InstallmentPlanPickerEvents) {
        let count = ineligibleCount(in: plans)
        if count > 0 {
            events.ineligibleShown(count: count)
        }
    }

    /// Chooses the plan `id` of `plans` in `selection`, written to `events` by how many payments it takes first. An
    /// `id` the picker lacks, or none, changes nothing: a plan stays chosen, as a radio button's choice does.
    static func choose(
        _ id: InstallmentPlan.ID?,
        in plans: [InstallmentPlan],
        selection: Binding<InstallmentPlan.ID?>,
        events: InstallmentPlanPickerEvents
    ) {
        guard let id, let plan = plans.first(where: { $0.id == id }) else { return }
        events.planChosen(payments: plan.paymentCount)
        selection.wrappedValue = id
    }

    /// "No interest": the badge on a plan whose interest is waived.
    static var noInterestWords: LocalizedStringResource {
        LocalizedStringResource(
            "No interest",
            bundle: #bundle,
            comment: """
                A badge on a plan to pay in installments whose interest is waived or refunded, so the person pays no \
                more than the price.
                """
        )
    }

    /// "Interest": the label of what a plan charges in interest, in all.
    static var interestWords: LocalizedStringResource {
        LocalizedStringResource(
            "Interest",
            bundle: #bundle,
            comment: "The label of the interest a plan to pay in installments charges in all, such as Interest ₹300."
        )
    }

    /// "Not available for this purchase": why a plan the person can't choose is dimmed, where the app gives no reason.
    static var ineligibleWords: LocalizedStringResource {
        LocalizedStringResource(
            "Not available for this purchase",
            bundle: #bundle,
            comment: "Under a plan to pay in installments that the person can't choose for what they're buying."
        )
    }
}

/// What an installment plan picker writes to the log, under "ui.installment-plan-picker": the plan a person chooses,
/// by how many payments it takes, and how many plans show as not to be chosen. Never an amount, a rate or an
/// identifier.
struct InstallmentPlanPickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.installment-plan-picker"

    /// Events written to `log`, under the picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose a plan of `payments` payments.
    func planChosen(payments: Int) {
        log.info("planChosen payments=\(payments)")
    }

    /// `count` plans show as not to be chosen for this purchase.
    func ineligibleShown(count: Int) {
        log.debug("ineligibleShown count=\(count)")
    }
}

/// An installment plan picker's lengths where it's drawn: its tokens over the theme's.
struct InstallmentPlanPickerMetrics: Hashable {
    /// The space between the lines of a plan's row.
    let lineSpacing: CGFloat

    /// The metrics of a picker with `tokens` in `theme`.
    init(_ tokens: InstallmentPlanPickerTokens, in theme: ResolvedTheme) {
        lineSpacing = TokenSafety.spacing(tokens.lineSpacing, in: theme, standard: theme.spacing.xxSmall)
    }
}
