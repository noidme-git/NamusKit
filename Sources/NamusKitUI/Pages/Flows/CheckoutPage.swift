import SwiftUI

/// The states checkout is shown in: choosing the address; choosing how to pay; an order too large to pay for on
/// delivery; and reviewing the order before it's placed.
enum CheckoutState: PageState {
    case address
    case payment
    case payOnDeliveryUnavailable
    case review

    static let gallery = CheckoutState.address
}

/// An order on its way through checkout: the step it's at, the address and the way to pay chosen, whether it's gift
/// wrapped, and what it comes to, with every fee a line of its own. A value the page keeps; every change a person
/// makes goes through it.
struct CheckoutOrder: Equatable {
    /// The largest subtotal that can be paid for on delivery, in rupees.
    static let payOnDeliveryLimit: Decimal = 5_000
    /// What gift wrap costs, in rupees: an add-on that starts off.
    static let giftWrapFee: Decimal = 49
    /// The steps' identifiers, in order.
    static let stepIDs = ["address", "payment", "review"]

    /// The step the order is at, from 0.
    var step: Int
    /// The identifier of the address chosen.
    var addressID: String?
    /// The identifier of the way to pay chosen; nil until one is.
    var methodID: String?
    /// Whether the order is gift wrapped, for ``giftWrapFee``. Off until a person chooses it.
    var giftWrap = false
    /// Whether the order has been placed.
    private(set) var isPlaced = false
    /// What's being bought.
    let items: [CartContents.Item]

    /// The order as `state` shows it: the cart's three lines, or two dearer ones for an order over the limit for
    /// paying on delivery, with the default address chosen.
    init(_ state: CheckoutState) {
        let products = state == .payOnDeliveryUnavailable ? ["p13", "p19"] : ["p03", "p08", "p07"]
        items = products.map { CartContents.Item(product: SampleShop.product($0)) }
        addressID = SampleShop.addresses.first(where: \.isDefault)?.id
        switch state {
        case .address:
            step = 0
        case .payment:
            step = 1
            // The way the customer paid last time.
            methodID = "upi"
        case .payOnDeliveryUnavailable:
            step = 1
        case .review:
            step = 2
            methodID = "upi"
        }
    }

    /// The address chosen.
    var address: PostalAddress? {
        SampleShop.addresses.first { $0.id == addressID }
    }

    /// The way to pay chosen.
    var method: SamplePaymentMethod? {
        SampleShop.paymentMethods.first { $0.id == methodID }
    }

    /// How many items are being bought.
    var itemCount: Int {
        items.reduce(0) { $0 + $1.quantity }
    }

    /// What the items cost, in rupees.
    var subtotal: Decimal {
        items.reduce(0) { $0 + $1.product.price * Decimal($1.quantity) }
    }

    /// What delivery costs, in rupees: as the cart charges it.
    var delivery: Decimal {
        CartContents.delivery(for: subtotal)
    }

    /// What the way to pay chosen costs, in rupees.
    var paymentFee: Decimal {
        method?.fee ?? 0
    }

    /// What the order comes to, in rupees: the items, delivery, the way to pay, and gift wrap where it's chosen.
    var total: Decimal {
        subtotal + delivery + paymentFee + (giftWrap ? Self.giftWrapFee : 0)
    }

    /// The summary's lines, every fee a line of its own, shown from the first step: the items, delivery, the way to
    /// pay's fee and gift wrap, where each applies. They add up to ``total``.
    var breakdown: [Fact] {
        var lines = [
            Fact(
                id: "items",
                label: Text(verbatim: "Items (\(itemCount))"),
                value: .shown(SampleShop.amount(subtotal))
            ),
            Fact(
                id: "delivery",
                label: Text(verbatim: "Delivery"),
                value: .shown(delivery == 0 ? Text(verbatim: "Free") : SampleShop.amount(delivery))
            )
        ]
        if paymentFee > 0, let method {
            lines.append(Fact(
                id: "paymentFee",
                label: Text(verbatim: "\(method.title) fee"),
                value: .shown(SampleShop.amount(paymentFee))
            ))
        }
        if giftWrap {
            lines.append(Fact(
                id: "giftWrap",
                label: Text(verbatim: "Gift wrap"),
                value: .shown(SampleShop.amount(Self.giftWrapFee))
            ))
        }
        return lines
    }

    /// The steps as the progress shows them: done, current or to come.
    var steps: [ProgressStep] {
        let titles = ["Address", "Payment", "Review"]
        return Self.stepIDs.indices.map { index in
            ProgressStep(
                id: Self.stepIDs[index],
                title: Text(verbatim: titles[index]),
                status: index < step ? .complete : index == step ? .current : .upcoming
            )
        }
    }

    /// Whether the step lets people go on: an address the shop delivers to, then a way to pay it allows; on the last
    /// step, whether the order can be placed.
    var canContinue: Bool {
        switch step {
        case 0: hasAddress
        case 1: hasMethod
        default: hasAddress && hasMethod
        }
    }

    private var hasAddress: Bool {
        address.map { reason(for: $0) == nil } ?? false
    }

    private var hasMethod: Bool {
        method.map { allows($0) } ?? false
    }

    /// Why the order can't be delivered to `address`; nil where it can.
    func reason(for address: PostalAddress) -> Text? {
        SampleShop.delivers(to: address.postalCode) ? nil : Text(verbatim: "We don't deliver here yet")
    }

    /// Whether the order can be paid for with `method`: paying on delivery only up to its limit.
    func allows(_ method: SamplePaymentMethod) -> Bool {
        !method.isPayOnDelivery || subtotal <= Self.payOnDeliveryLimit
    }

    /// Why the order can't be paid for with `method`, its amounts written as `locale` writes money; nil where it can.
    func reason(for method: SamplePaymentMethod, in locale: Locale) -> Text? {
        guard !allows(method) else { return nil }
        let limit = SampleShop.money(Self.payOnDeliveryLimit, in: locale)
        return Text(verbatim: "Available for orders up to \(limit)")
    }

    /// Goes back to the step with the identifier `id`, where it's one already done; a step to come stays out of reach.
    mutating func goBack(to id: String) {
        guard let index = Self.stepIDs.firstIndex(of: id), index < step else { return }
        step = index
    }

    /// The outcome the order goes to once it's placed: placed, to be paid for on delivery; otherwise its payment,
    /// pending until the bank confirms it.
    var outcome: OutcomeState {
        method?.isPayOnDelivery == true ? .orderPlaced : .paymentPending
    }

    /// Places the order: only from the last step, with every step's choice made.
    mutating func place() {
        guard step == Self.stepIDs.count - 1, canContinue else { return }
        isPlaced = true
    }
}

/// Checkout in three steps: where to deliver, how to pay, and a review of the order with gift wrap to add, under the
/// steps' progress and beside the order's summary, over a bar to go on and, last, to place the order.
///
/// It fills the step flow template with a ``StepProgress`` whose steps done can be gone back to, ``AddressCard``s to
/// choose from, one the shop doesn't deliver to unavailable with its reason, a ``ChoiceGroup`` of
/// ``PaymentMethodRow``s whose fees show before they're chosen and where paying on delivery is turned off, with its
/// limit, for an order over it, a review with gift wrap that starts off, a ``PriceBreakdown`` with every fee from the
/// first step, and an ``ActionBar``. Placing the order opens its outcome.
struct CheckoutPage: View {
    @State private var order: CheckoutOrder
    @State private var showsOutcome = false

    /// Checkout in `state`.
    init(state: CheckoutState) {
        _order = State(initialValue: CheckoutOrder(state))
    }

    var body: some View {
        StepFlowTemplate(step: $order.step, count: CheckoutOrder.stepIDs.count, canContinue: order.canContinue) {
            switch order.step {
            case 0: CheckoutAddressStep(order: $order)
            case 1: CheckoutPaymentStep(order: $order)
            default: CheckoutReviewStep(order: $order)
            }
        } progress: {
            StepProgress(order.steps) { id in
                order.goBack(to: id)
            }
        } summary: {
            PriceBreakdown(lines: order.breakdown, total: SampleShop.rupees(order.total))
        } summaryLabel: {
            PriceText(SampleShop.rupees(order.total))
        } bar: { flow in
            if flow.isLast {
                ActionBar(primary: BarAction(String("Place Order"), isEnabled: order.canContinue) { place() }) {
                    PriceLabel(SampleShop.rupees(order.total), caption: Text(verbatim: "Inclusive of all taxes"))
                }
            } else {
                ActionBar(primary: BarAction(String("Continue")) { flow.next() }) {
                    PriceLabel(SampleShop.rupees(order.total), caption: Text(verbatim: "Inclusive of all taxes"))
                }
            }
        }
        .navigationTitle(Text(verbatim: "Checkout"))
        .navigationDestination(isPresented: $showsOutcome) {
            OutcomePage(state: order.outcome, order: order)
        }
    }

    /// Places the order, and shows its outcome once it's placed.
    private func place() {
        order.place()
        showsOutcome = order.isPlaced
    }
}

/// Checkout's first step: the customer's addresses, the one chosen marked, and one the shop doesn't deliver to
/// unavailable with its reason.
private struct CheckoutAddressStep: View {
    @Binding var order: CheckoutOrder

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            Text(verbatim: "Deliver to")
                .textRole(.headline)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            ForEach(SampleShop.addresses) { address in
                let reason = order.reason(for: address)
                AddressCard(
                    address,
                    isSelected: order.addressID == address.id,
                    note: reason,
                    isAvailable: reason == nil,
                    onSelect: { order.addressID = address.id }
                )
            }
        }
    }
}

/// Checkout's second step: the ways to pay, each with its fee, and paying on delivery turned off, with its limit, for
/// an order over it.
private struct CheckoutPaymentStep: View {
    @Binding var order: CheckoutOrder

    @Environment(\.locale) private var locale

    var body: some View {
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
    }
}

/// Checkout's last step: where the order goes, how it's paid for, what's in it, and gift wrap, off until chosen, its
/// fee in its label.
private struct CheckoutReviewStep: View {
    @Binding var order: CheckoutOrder

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            if let address = order.address {
                AddressCard(address)
            }
            if let method = order.method {
                ListRow(Text(verbatim: method.title), subtitle: Text(verbatim: method.detail))
            }
            ForEach(order.items) { item in
                ListRow(
                    Text(verbatim: item.product.name),
                    subtitle: Text(verbatim: "Quantity \(item.quantity)"),
                    trailing: { PriceText(SampleShop.rupees(item.product.price * Decimal(item.quantity))) }
                )
            }
            Toggle(isOn: $order.giftWrap) {
                Text(verbatim: "Gift wrap it for \(SampleShop.money(CheckoutOrder.giftWrapFee, in: locale))")
            }
            .toggleStyle(.selectionMark)
        }
    }
}

#Preview("Checkout") {
    PagePreview(.checkout) { (state: CheckoutState) in
        CheckoutPage(state: state)
    }
}
