import NamusKitUI
import SwiftUI

/// Checkout's offers: each as the list shows it, applied, able to be applied, or out of the order's reach.
extension CheckoutOrder {
    /// The shop's offers as its list shows them, their amounts written as `locale` writes money: applied, able to be
    /// applied, or, where the order is short of what one needs, how much more it needs and how far it is towards it.
    func offers(in locale: Locale) -> [Promotion] {
        Self.offerTerms.map { offer in
            let discount = SampleShop.money(offer.discount, in: locale)
            let title = offer.minimum > 0
                ? "\(discount) off orders over \(SampleShop.money(offer.minimum, in: locale))"
                : "\(discount) off your first order"
            return Promotion(
                id: offer.id,
                title: Text(verbatim: title),
                detail: offer.minimum > 0 ? nil : Text(verbatim: "No code needed"),
                status: status(of: offer.id, minimum: offer.minimum, in: locale)
            )
        }
    }

    /// Where the offer `id`, which needs a subtotal of `minimum`, stands on the order.
    private func status(of id: String, minimum: Decimal, in locale: Locale) -> Promotion.Status {
        if offerID == id {
            return .applied
        }
        let short = shortfall(for: id)
        guard short > 0 else { return .applicable }
        let progress = NSDecimalNumber(decimal: subtotal / minimum).doubleValue
        let more = SampleShop.money(short, in: locale)
        return .ineligible(reason: Text(verbatim: "Add \(more) more to use this offer"), progress: progress)
    }

    /// How much the subtotal is short of what the offer `id` needs, in rupees; nothing where it reaches it.
    func shortfall(for id: String) -> Decimal {
        let minimum = Self.offerTerms.first { $0.id == id }?.minimum ?? 0
        return max(0, minimum - subtotal)
    }
}

/// One of the shop's offers at checkout: what it takes off, in rupees, and the least subtotal it needs, nothing for an
/// offer every order can use.
struct CheckoutOfferTerms: Equatable {
    /// The offer's identifier.
    let id: String
    /// What it takes off, in rupees.
    let discount: Decimal
    /// The least subtotal it needs, in rupees.
    let minimum: Decimal
}

/// What a way to pay asks for under its row once it's chosen: a payment ID, or the card's security code. The other ways
/// ask for nothing there.
enum CheckoutPaymentDetail: Equatable {
    case paymentID
    case securityCode

    /// What `method` asks for once it's chosen; nil where it asks for nothing.
    init?(for method: SamplePaymentMethod) {
        switch method.id {
        case "bankApp": self = .paymentID
        case "card": self = .securityCode
        default: return nil
        }
    }
}

/// Checkout's second step: the shop's offers to apply; the gift card's balance to put towards the order; and the ways
/// to pay, each with its fee, paying on delivery turned off, with its limit, for an order over it, and the bank app and
/// the card opening what they ask for under their rows once chosen. Under them, once people try to go on without one
/// chosen, a warning that says to choose one, which VoiceOver hears as it shows. The payment ID typed is the order's,
/// so going to the review and back keeps it; the security code stays on the step, which the order never keeps, so it's
/// asked for again each time the step shows.
struct CheckoutPaymentStep: View {
    @Binding var order: CheckoutOrder
    @State private var securityCode = ""

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            PromotionList(
                String("Offers"),
                promotions: order.offers(in: locale),
                collapsedCount: nil,
                onApply: { id in order.apply(offer: id) },
                onRemove: { _ in order.removeOffer() }
            )
            StoredBalanceRow(
                String("Gift card balance"),
                available: Text(verbatim: "\(money(CheckoutOrder.balance)) available"),
                applied: Text(verbatim: "\(money(order.balanceApplied)) applied"),
                remainder: order.total > 0 ? Text(verbatim: "Pay \(money(order.total)) another way") : nil,
                isOn: $order.usesBalance
            )
            VStack(alignment: .leading, spacing: theme.spacing.medium) {
                ChoiceGroup(
                    Text(verbatim: "Pay with"),
                    options: SampleShop.paymentMethods,
                    selection: $order.methodID
                ) { method in
                    PaymentMethodRow(
                        Text(verbatim: method.title),
                        detail: Text(verbatim: method.detail),
                        fee: method.fee.map(SampleShop.rupees)
                    )
                } disabledReason: { method in
                    order.reason(for: method, in: locale)
                }
                .expandedContent { method in
                    CheckoutPaymentDetail(for: method).map { field(for: $0) }
                }
                if order.showsMissing {
                    Banner(
                        String("Choose how to pay to continue"),
                        systemImage: "exclamationmark.circle",
                        tone: .warning
                    )
                    .bannerAnnounces(.whenFirstShown)
                }
            }
        }
    }

    /// The field `detail` opens under its way to pay.
    private func field(for detail: CheckoutPaymentDetail) -> FormField {
        switch detail {
        case .paymentID:
            FormField(
                String("Payment ID"),
                text: $order.paymentID,
                prompt: Text(verbatim: "name@bank"),
                help: Text(verbatim: "Or pay from a bank app on this phone")
            )
        case .securityCode:
            FormField(
                String("Security code"),
                text: $securityCode,
                help: Text(verbatim: "The three digits on the back of your card"),
                isSecure: true
            )
        }
    }

    /// `amount` in rupees, as the reader's locale writes money.
    private func money(_ amount: Decimal) -> String {
        SampleShop.money(amount, in: locale)
    }
}
