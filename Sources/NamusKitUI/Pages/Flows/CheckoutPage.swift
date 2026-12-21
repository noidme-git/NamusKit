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

/// An order on its way through checkout: the cart it started from, the step it's at, the address and the way to pay
/// chosen, whether it's gift wrapped, and what it comes to: the cart's summary, with checkout's own fees after it,
/// every fee a line of its own. A value the page keeps; every change a person makes goes through it.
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
    /// The cart checkout started from: its lines, their quantities, its coupon and its delivery, which the order keeps
    /// as they were.
    let cart: CartContents
    /// The step people last tried to go on from before its choice was made; nil until they do.
    private var refusedStep: Int?

    /// The order of what `cart` holds, at its first step, with the default address chosen and no way to pay yet.
    init(cart: CartContents) {
        self.cart = cart
        step = 0
        addressID = SampleShop.addresses.first(where: \.isDefault)?.id
    }

    /// The order as `state` shows it: the cart's three lines, or two dearer ones for an order over the limit for
    /// paying on delivery, with the default address chosen.
    init(_ state: CheckoutState) {
        let isLarge = state == .payOnDeliveryUnavailable
        self.init(cart: isLarge ? CartContents(buying: ["p13", "p19"]) : CartContents(.lines))
        switch state {
        case .address:
            break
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

    /// What's being bought: the cart's lines that can be bought.
    var items: [CartContents.Item] {
        cart.available
    }

    /// The address chosen.
    var address: PostalAddress? {
        SampleShop.addresses.first { $0.id == addressID }
    }

    /// The way to pay chosen.
    var method: SamplePaymentMethod? {
        SampleShop.paymentMethods.first { $0.id == methodID }
    }

    /// What the items cost, in rupees, as the cart counts them: the limit for paying on delivery is measured on it.
    var subtotal: Decimal {
        cart.subtotal
    }

    /// What delivery costs, in rupees: as the cart charges it.
    var delivery: Decimal {
        cart.delivery
    }

    /// What the way to pay chosen costs, in rupees.
    var paymentFee: Decimal {
        method?.fee ?? 0
    }

    /// What the order comes to, in rupees: the cart's total, then the way to pay's fee, and gift wrap where it's
    /// chosen.
    var total: Decimal {
        cart.total + paymentFee + (giftWrap ? Self.giftWrapFee : 0)
    }

    /// The summary's lines, every fee a line of its own, shown from the first step: the cart's, with its coupon, then
    /// the way to pay's fee and gift wrap, where each applies. Their amounts add up to ``total``.
    var summary: [SummaryLine] {
        var lines = cart.summary
        if paymentFee > 0, let method {
            lines.append(SummaryLine(id: "paymentFee", label: "\(method.title) fee", amount: paymentFee))
        }
        if giftWrap {
            lines.append(SummaryLine(id: "giftWrap", label: "Gift wrap", amount: Self.giftWrapFee))
        }
        return lines
    }

    /// The summary as the breakdown shows it: a fact for each of its lines.
    var breakdown: [Fact] {
        summary.map(\.fact)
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

    /// Whether the step says what's missing to go on: once people try to go on from it before its choice is made,
    /// until they make it.
    var showsMissing: Bool {
        refusedStep == step && !canContinue
    }

    /// Takes in a try to go on from the step: where its choice isn't made yet, the step says what's missing.
    mutating func tryToContinue() {
        if !canContinue {
            refusedStep = step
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

    /// Whether the order can be placed now: from the last step, with every step's choice made, and only once.
    var canPlace: Bool {
        step == Self.stepIDs.count - 1 && canContinue && !isPlaced
    }

    /// Places the order, where it can be placed.
    mutating func place() {
        guard canPlace else { return }
        isPlaced = true
    }
}

/// Checkout in three steps: where to deliver, how to pay, and a review of the order with gift wrap to add, under the
/// steps' progress and beside the order's summary, over a bar to go on and, last, to place the order. It starts from
/// the cart it's given: its summary is the cart's, coupon and all, with checkout's own fees after it.
///
/// It fills the step flow template with a ``StepProgress`` whose steps done can be gone back to, ``AddressCard``s to
/// choose from, one the shop doesn't deliver to unavailable with its reason, a ``ChoiceGroup`` of
/// ``PaymentMethodRow``s whose fees show before they're chosen and where paying on delivery is turned off, with its
/// limit, for an order over it, a review whose parts each have a ``SectionHeader`` and whose gift wrap starts off, a
/// ``PriceBreakdown`` with every fee from the first step, and an ``ActionBar``. Placing the order opens its outcome,
/// and Place Order is turned off once it's placed, so going back can't place it twice.
struct CheckoutPage: View {
    @State private var order: CheckoutOrder
    @State private var showsOutcome = false
    private let onPlaced: () -> Void
    private let onLeave: (() -> Void)?

    /// Checkout of what `cart` holds, from its first step. The cart sets the order up once, as it stands when checkout
    /// opens.
    ///
    /// - Parameters:
    ///   - cart: What's bought.
    ///   - onPlaced: What placing the order does where checkout started, such as the cart letting its lines go.
    ///   - onLeave: What the outcome's Continue Shopping does: close the flow, back where it started. Without it, the
    ///     outcome offers no way on.
    init(cart: CartContents, onPlaced: @escaping () -> Void = {}, onLeave: (() -> Void)? = nil) {
        _order = State(initialValue: CheckoutOrder(cart: cart))
        self.onPlaced = onPlaced
        self.onLeave = onLeave
    }

    /// Checkout in `state`, with nowhere to leave to once the order is placed. The state sets the page up once, as it
    /// opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: CheckoutState) {
        _order = State(initialValue: CheckoutOrder(state))
        onPlaced = {}
        onLeave = nil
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
                ActionBar(primary: BarAction(String("Place Order"), isEnabled: order.canPlace) { place() }) {
                    PriceLabel(SampleShop.rupees(order.total), caption: Text(verbatim: "Inclusive of all taxes"))
                }
            } else {
                ActionBar(primary: BarAction(String("Continue")) { goOn(flow) }) {
                    PriceLabel(SampleShop.rupees(order.total), caption: Text(verbatim: "Inclusive of all taxes"))
                }
            }
        }
        .navigationTitle(Text(verbatim: "Checkout"))
        .navigationDestination(isPresented: $showsOutcome) {
            OutcomePage(state: order.outcome, order: order, onLeave: onLeave)
        }
    }

    /// Goes on to the next step, or, where the step's choice isn't made, stays, says what's missing, and has the
    /// template write the try and play its warning.
    private func goOn(_ flow: StepFlowProxy) {
        order.tryToContinue()
        flow.next()
    }

    /// Places the order, once, tells where checkout started, and shows the order's outcome.
    private func place() {
        guard order.canPlace else { return }
        order.place()
        onPlaced()
        showsOutcome = true
    }
}

/// Checkout's first step: the customer's addresses, each card a row of a choice group, the one chosen marked, and one
/// the shop doesn't deliver to unavailable with its reason.
private struct CheckoutAddressStep: View {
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

/// Checkout's second step: the ways to pay, each with its fee, and paying on delivery turned off, with its limit, for
/// an order over it; under them, once people try to go on without one chosen, a warning that says to choose one,
/// which VoiceOver hears as it shows.
private struct CheckoutPaymentStep: View {
    @Binding var order: CheckoutOrder

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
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
            if order.showsMissing {
                Banner(String("Choose how to pay to continue"), systemImage: "exclamationmark.circle", tone: .warning)
                    .bannerAnnounces(.whenFirstShown)
            }
        }
    }
}

/// Checkout's last step: where the order goes, how it's paid for and what's in it, each a section under a
/// ``SectionHeader`` that VoiceOver's rotor moves between as headings, and gift wrap, off until chosen, its fee in its
/// label.
private struct CheckoutReviewStep: View {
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
                }
            }
            section("Items") {
                ForEach(order.items) { item in
                    ListRow(
                        Text(verbatim: item.product.name),
                        subtitle: Text(verbatim: "Quantity \(item.quantity)"),
                        trailing: { PriceText(SampleShop.rupees(item.product.price * Decimal(item.quantity))) }
                    )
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

#Preview("Checkout") {
    PagePreview(.checkout) { (state: CheckoutState) in
        CheckoutPage(state: state)
    }
}
