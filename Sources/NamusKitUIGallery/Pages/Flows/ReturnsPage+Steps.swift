import NamusKitUI
import SwiftUI

/// The return's first step: the order's lines, several to choose, one sold as final sale unavailable with its reason,
/// and why they're going back, chosen from a menu whose help says what a change of mind costs; under them, once people
/// try to go on without both, a warning that says which is missing.
struct ReturnItemsStep: View {
    @Binding var request: ReturnRequest

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            ChoiceGroup(
                Text(verbatim: "Return which items"),
                options: request.lines,
                selection: $request.chosen
            ) { item in
                CartRow(item.line, quantity: item.quantity)
            } disabledReason: { item in
                request.reason(for: item)
            }
            FormField(
                Text(verbatim: "Why are they going back?"),
                selection: $request.reasonID,
                options: ReturnRequest.reasons,
                placeholder: Text(verbatim: "Choose a reason"),
                help: Text(verbatim: "A change of mind costs \(fee) for the pickup; the other reasons cost nothing."),
                isRequired: true
            )
            ReturnMissingNote(missing: request.missing)
        }
    }

    private var fee: String {
        SampleShop.money(ReturnRequest.pickupFee, in: locale)
    }
}

/// The return's second step: the courier's slots to collect the items in, a full one struck through; under them, once
/// people try to go on without one chosen, a warning that says to choose one.
struct ReturnPickupStep: View {
    @Binding var request: ReturnRequest

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            SlotPicker(String("Pickup slot"), slots: ReturnRequest.slots, selection: $request.slotID)
            ReturnMissingNote(missing: request.missing)
        }
    }
}

/// Under a step, once people try to go on from it before its choices are made, a warning that says what to choose,
/// which VoiceOver hears as it shows; nothing otherwise.
struct ReturnMissingNote: View {
    let missing: ReturnRequest.Missing?

    var body: some View {
        if let missing {
            Banner(words(missing), systemImage: "exclamationmark.circle", tone: .warning)
                .bannerAnnounces(.whenFirstShown)
        }
    }

    /// What the warning says for `missing`.
    private func words(_ missing: ReturnRequest.Missing) -> String {
        switch missing {
        case .items: "Choose at least one item to continue"
        case .reason: "Choose a reason to continue"
        case .itemsAndReason: "Choose at least one item and a reason to continue"
        case .slot: "Choose a pickup slot to continue"
        }
    }
}

/// The return's last step: what goes back, when it's collected, and where the refund goes, each a section under a
/// ``SectionHeader`` that VoiceOver's rotor moves between as headings.
struct ReturnReviewStep: View {
    let request: ReturnRequest

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            section("Returning") {
                ForEach(request.returning) { item in
                    CartRow(item.line, quantity: item.quantity)
                }
                if let reason = request.reason {
                    reason.title.textRole(.secondary)
                }
            }
            if let slot = request.slot {
                section("Pickup") {
                    ListRow(Text(verbatim: OrderDates.day(slot.interval.start, in: locale)), subtitle: hours(of: slot))
                }
            }
            section("Refund to") {
                ListRow(Text(verbatim: "Bank app"), subtitle: Text(verbatim: "The way the order was paid for"))
            }
        }
    }

    /// The hours `slot` runs, as the reader's locale writes them.
    private func hours(of slot: TimeSlot) -> Text {
        Text(slot.interval.start..<slot.interval.end, format: .interval.hour().minute())
    }

    /// A section of the review: its title as a heading, over what it holds.
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(title)
            content()
        }
    }
}

/// The return requested: that a courier collects the items in the slot chosen, the refund and the pickup as facts, and,
/// where it `goesBackToOrder`, Back to Order, which goes back to the order's page that opened it.
struct ReturnOutcome: View {
    let request: ReturnRequest
    /// Whether the order's page opened the flow, so the outcome offers to go back to it.
    let goesBackToOrder: Bool

    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OutcomeTemplate(
            String("Return requested"),
            status: .success,
            detail: Text(verbatim: """
                A courier collects the items in the slot you chose. The refund goes back the way the order was paid \
                for once they're checked.
                """),
            facts: {
                FactRow(Fact(
                    id: "refund",
                    label: Text(verbatim: "Refund"),
                    value: .shown(SampleShop.amount(request.refund))
                ))
                if let slot = request.slot {
                    FactRow(Fact(
                        id: "pickup",
                        label: Text(verbatim: "Pickup"),
                        value: .shown(Text(verbatim: OrderDates.day(slot.interval.start, in: locale)))
                    ))
                }
            },
            bar: {
                if goesBackToOrder {
                    ActionBar(primary: BarAction(String("Back to Order")) { dismiss() })
                }
            }
        )
    }
}
