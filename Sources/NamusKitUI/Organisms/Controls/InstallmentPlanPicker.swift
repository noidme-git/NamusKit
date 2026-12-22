import NamusKitCore
import SwiftUI

/// A choice between plans to pay for a purchase in installments, such as no-cost monthly plans or a pay-in-four plan,
/// each as the app or its payment provider worked it out.
///
/// The picker shows the app's ``InstallmentPlan``s as a ``ChoiceGroup``'s rows, one chosen at a time, as a radio
/// button's: each named by its months, "6 months", or its payments, "4 payments", with "No interest" where its interest
/// is waived; then what each payment is and how often, "₹1,300 a month"; then the interest it charges in all, with its
/// yearly rate where the app gives one, and the total. A plan the person can't choose is dimmed, with the app's reason
/// under it, such as "Orders over ₹3,000", or "Not available for this purchase" where the app gives none. The kit works
/// nothing out: every amount and rate is the app's, so what a person reads is what they will pay.
///
/// ```swift
/// InstallmentPlanPicker("Pay in installments", plans: offer.plans, selection: $planID)
/// ```
///
/// - States: chosen or not; interest waived; not available for this purchase, with or without the app's reason.
/// - Interactions: a tap on a plan chooses it.
///
/// VoiceOver reads the plans as a group named by the title, and each plan as one button, its name, its badge, its
/// payment, its interest and its total, then why it can't be chosen, selected while it's chosen and dimmed while it
/// can't be chosen. The rows wrap at every text size and start at the leading edge, so they mirror in right-to-left
/// languages. The space between a plan's lines comes from ``InstallmentPlanPickerTokens``; the group's look from
/// ``ChoiceGroupTokens``.
///
/// It writes to the log under "ui.installment-plan-picker": at info the plan a person chooses, by how many payments it
/// takes; at debug how many plans show as not to be chosen. Never an amount, a rate or an identifier. Its choice group
/// writes its own taps.
///
/// Don't use it to work out a plan: give it the plans the app or its payment provider worked out.
///
/// - Made of: a ``ChoiceGroup`` whose rows hold the plan's name in the headline role beside a ``Badge``, its payment,
///   and ``FactRow``s for its interest and total, in a ``FlowStack``.
/// - Used by: an app's checkout and its product pages' payment offers.
public struct InstallmentPlanPicker: View {
    private let title: Text
    private let plans: [InstallmentPlan]
    private let selection: Binding<InstallmentPlan.ID?>

    /// Creates an installment plan picker titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Pay in installments".
    ///   - plans: The plans the app worked out, in order.
    ///   - selection: The identifier of the chosen plan; nil for none.
    public init(_ titleKey: LocalizedStringKey, plans: [InstallmentPlan], selection: Binding<InstallmentPlan.ID?>) {
        self.init(Text(titleKey), plans: plans, selection: selection)
    }

    /// Creates an installment plan picker titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        plans: [InstallmentPlan],
        selection: Binding<InstallmentPlan.ID?>
    ) {
        self.init(Text(titleResource), plans: plans, selection: selection)
    }

    /// Creates an installment plan picker titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        plans: [InstallmentPlan],
        selection: Binding<InstallmentPlan.ID?>
    ) {
        self.init(Text(title), plans: plans, selection: selection)
    }

    /// Creates an installment plan picker titled by a `Text` you have formatted or styled.
    public init(_ title: Text, plans: [InstallmentPlan], selection: Binding<InstallmentPlan.ID?>) {
        self.title = title
        self.plans = plans
        self.selection = selection
    }

    @EnvironmentLog private var log

    /// The picker.
    public var body: some View {
        let events = InstallmentPlanPickerEvents(log: log)
        ChoiceGroup(
            title,
            options: plans,
            selection: Binding {
                selection.wrappedValue
            } set: { id in
                InstallmentPlanPickerLook.choose(id, in: plans, selection: selection, events: events)
            }
        ) { plan in
            InstallmentPlanRow(plan: plan)
        } disabledReason: { plan in
            InstallmentPlanPickerLook.reason(for: plan)
        }
        .onAppear {
            InstallmentPlanPickerLook.ineligibleShown(in: plans, events: events)
        }
        .onChange(of: InstallmentPlanPickerLook.ineligibleCount(in: plans)) {
            InstallmentPlanPickerLook.ineligibleShown(in: plans, events: events)
        }
    }
}

/// One plan's row: its name and badge, its payment, its interest and its total.
private struct InstallmentPlanRow: View {
    let plan: InstallmentPlan

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        let metrics = InstallmentPlanPickerMetrics(theme.components.installmentPlanPicker, in: theme)
        VStack(alignment: .leading, spacing: metrics.lineSpacing) {
            FlowStack(spacing: \.xSmall) {
                Text(InstallmentPlanPickerLook.countWords(plan))
                    .textRole(.headline)
                if plan.isInterestWaived {
                    Badge(Text(InstallmentPlanPickerLook.noInterestWords), tone: .success)
                }
            }
            Text(InstallmentPlanPickerLook.paymentWords(plan, locale: locale))
                .textRole(.price)
                .fixedSize(horizontal: false, vertical: true)
            FactRow(
                id: "interest",
                label: Text(InstallmentPlanPickerLook.interestWords),
                price: plan.interest,
                zero: .amount
            )
            if let rate = InstallmentPlanPickerLook.shownRate(of: plan) {
                Text(InstallmentPlanPickerLook.rateWords(rate, locale: locale))
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            FactRow(id: "total", label: Text(PriceBreakdownLook.totalWords), price: plan.total, zero: .amount)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

#Preview {
    @Previewable @State var plan: InstallmentPlan.ID? = "3"
    let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
    ThemesPreview {
        InstallmentPlanPicker(
            String("Pay in installments"),
            plans: [
                InstallmentPlan(
                    id: "3",
                    paymentCount: 3,
                    payment: rupees(2_500),
                    interest: rupees(0),
                    total: rupees(7_500),
                    isInterestWaived: true
                ),
                InstallmentPlan(
                    id: "6",
                    paymentCount: 6,
                    payment: rupees(1_300),
                    interest: rupees(300),
                    annualInterestRate: 0.15,
                    total: rupees(7_800)
                ),
                InstallmentPlan(
                    id: "12",
                    paymentCount: 12,
                    payment: rupees(680),
                    interest: rupees(660),
                    total: rupees(8_160),
                    isEligible: false
                )
            ],
            selection: $plan
        )
        .frame(width: 340)
    }
}
