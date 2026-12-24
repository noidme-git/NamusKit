import NamusKitUI
import SwiftUI

/// Checkout's first step: the customer's addresses, each card a row of a choice group, the one chosen marked, and one
/// the shop doesn't deliver to unavailable with its reason.
struct CheckoutAddressStep: View {
    @Binding var order: CheckoutOrder

    var body: some View {
        ChoiceGroup(
            Text(verbatim: "Deliver to"),
            options: SampleShop.addresses,
            selection: $order.addressID
        ) { address in
            AddressCard(address)
        } disabledReason: { address in
            order.reason(for: address)
        }
    }
}

/// Checkout's last step: where the order goes, how it's paid for, with what the gift card's balance pays where it's
/// used, and what's in it, each a section under a
/// ``SectionHeader`` that VoiceOver's rotor moves between as headings, and gift wrap, off until chosen, its fee in its
/// label.
struct CheckoutReviewStep: View {
    @Binding var order: CheckoutOrder

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            if let address = order.address {
                section("Deliver to") {
                    AddressCard(address)
                }
            }
            if let method = order.method {
                section("Payment") {
                    ListRow(Text(verbatim: method.title), subtitle: Text(verbatim: method.detail))
                    if order.balanceApplied > 0 {
                        let applied = SampleShop.money(order.balanceApplied, in: locale)
                        ListRow(Text(verbatim: "Gift card balance"), subtitle: Text(verbatim: "\(applied) applied"))
                    }
                }
            }
            section("Items") {
                ForEach(order.items) { item in
                    OrderItemRow(item: item)
                }
            }
            Toggle(isOn: $order.giftWrap) {
                Text(verbatim: "Gift wrap it for \(SampleShop.money(CheckoutOrder.giftWrapFee, in: locale))")
            }
            .toggleStyle(.selectionMark)
        }
    }

    /// A section of the review: its title as a heading, over what it holds.
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(title)
            content()
        }
    }
}
