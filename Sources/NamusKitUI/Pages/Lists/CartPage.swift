import SwiftUI

/// The states the cart is shown in: three lines; a line whose price changed since it was added; a line sold out;
/// empty; and loading.
enum CartState: PageState {
    case lines
    case priceChanged
    case outOfStock
    case empty
    case loading

    static let gallery = CartState.lines
}

/// One line of an order's summary: what it's for, and its amount in rupees, a discount's negative. The cart's summary
/// is a list of these, and checkout's is the cart's with its own fees after them; the facts the summary shows are made
/// from them, so the amounts that add up to a total are the ones on screen.
struct SummaryLine: Equatable, Identifiable {
    /// What the line is for, such as "delivery": its fact's identifier.
    let id: String
    /// What its label says.
    let label: String
    /// Its amount in rupees: negative for a discount.
    let amount: Decimal
    /// Whether an amount of nothing reads "Free", as delivery's does.
    var readsFreeAtZero = false

    /// The line as the summary shows it: its label, and its amount in the reader's money format, or "Free".
    var fact: Fact {
        Fact(
            id: id,
            label: Text(verbatim: label),
            value: .shown(readsFreeAtZero && amount == 0 ? Text(verbatim: "Free") : SampleShop.amount(amount))
        )
    }
}

/// What's in the cart: its lines and how many of each, the lines saved for later, and a coupon; and what they come
/// to, with every fee shown before checkout. A value the page keeps; every change a person makes goes through it.
struct CartContents: Equatable {
    /// One line of the cart: a product, how many, whether it can still be bought, and what it cost when it was added,
    /// where that's changed since.
    struct Item: Equatable, Identifiable {
        /// The product.
        var product: SampleProduct
        /// How many.
        var quantity = 1
        /// What it cost when it was added, in rupees, where its price has changed since; nil otherwise.
        var previousPrice: Decimal?
        /// Whether it can still be bought.
        var stock = StockStatus.inStock

        /// The line's identifier: its product's.
        var id: String {
            product.id
        }

        /// The line as a cart row shows it.
        var line: CartLine {
            CartLine(
                id: id,
                title: Text(verbatim: product.name),
                details: Text(verbatim: product.colour.title),
                image: ImageReference(id: product.id),
                price: SampleShop.rupees(product.price),
                originalPrice: product.mrp > product.price ? SampleShop.rupees(product.mrp) : nil,
                previousPrice: previousPrice.map(SampleShop.rupees),
                stock: stock
            )
        }
    }

    /// What delivery costs below the free-delivery threshold, in rupees.
    static let deliveryFee: Decimal = 49
    /// The subtotal from which delivery is free, in rupees.
    static let freeDeliveryFrom: Decimal = 1_499
    /// What the coupon's code takes off, in rupees.
    static let couponAmount: Decimal = 100
    /// The subtotal from which the coupon's code applies, in rupees.
    static let couponMinimum: Decimal = 999

    /// The lines to buy, in the order they were added.
    private(set) var items: [Item]
    /// The lines saved for later, the latest first.
    private(set) var saved: [Item]
    /// The coupon: none, applied, or turned down and why.
    private(set) var coupon = CouponField.Status.unapplied
    private let isLoading: Bool

    /// The cart as `state` shows it.
    init(_ state: CartState) {
        var items = ["p03", "p08", "p07"].map { Item(product: SampleShop.product($0)) }
        var saved = [Item(product: SampleShop.product("p16"))]
        switch state {
        case .lines, .loading:
            break
        case .priceChanged:
            // The bottle cost less when it was added.
            items[2].previousPrice = 499
        case .outOfStock:
            // The mug sold out after it was added.
            items[1].stock = .outOfStock
        case .empty:
            items = []
            saved = []
        }
        self.items = items
        self.saved = saved
        isLoading = state == .loading
    }

    /// A cart of one of each of the products with the identifiers `productIDs`, in that order, with nothing saved for
    /// later and no coupon.
    init(buying productIDs: [String]) {
        items = productIDs.map { Item(product: SampleShop.product($0)) }
        saved = []
        isLoading = false
    }

    /// The lines that can be bought: the only ones the totals count, and the ones an order buys.
    var available: [Item] {
        items.filter(\.stock.isAvailable)
    }

    /// How many items the totals count.
    var itemCount: Int {
        available.reduce(0) { $0 + $1.quantity }
    }

    /// What the lines that can be bought cost, in rupees.
    var subtotal: Decimal {
        available.reduce(0) { $0 + $1.product.price * Decimal($1.quantity) }
    }

    /// What they save on their MRP, in rupees.
    var savings: Decimal {
        available.reduce(0) { $0 + ($1.product.mrp - $1.product.price) * Decimal($1.quantity) }
    }

    /// What the coupon takes off while it's applied, in rupees.
    var couponDiscount: Decimal {
        switch coupon {
        case .applied: Self.couponAmount
        case .unapplied, .rejected: 0
        }
    }

    /// What delivering an order of `subtotal` costs, in rupees: free from the threshold up, and nothing while there's
    /// nothing to buy. The one rule for delivery: checkout charges what the cart shows.
    static func delivery(for subtotal: Decimal) -> Decimal {
        subtotal == 0 || subtotal >= freeDeliveryFrom ? 0 : deliveryFee
    }

    /// What delivery costs, in rupees.
    var delivery: Decimal {
        Self.delivery(for: subtotal)
    }

    /// What the order comes to, in rupees: the subtotal, less the coupon, plus delivery.
    var total: Decimal {
        subtotal - couponDiscount + delivery
    }

    /// How much more makes delivery free, in rupees; nothing once it is.
    var toFreeDelivery: Decimal {
        max(0, Self.freeDeliveryFrom - subtotal)
    }

    /// How far the subtotal has come to free delivery, from 0 to 1.
    var deliveryProgress: Double {
        min(1, NSDecimalNumber(decimal: subtotal / Self.freeDeliveryFrom).doubleValue)
    }

    /// The summary's lines, every fee among them: the items at their MRP, the discount on it, the coupon while it's
    /// applied, and delivery. Their amounts add up to ``total``.
    var summary: [SummaryLine] {
        var lines = [SummaryLine(id: "items", label: "Items (\(itemCount))", amount: subtotal + savings)]
        if savings > 0 {
            lines.append(SummaryLine(id: "discount", label: "Discount on MRP", amount: -savings))
        }
        if couponDiscount > 0 {
            lines.append(SummaryLine(id: "coupon", label: "Coupon \(SampleShop.couponCode)", amount: -couponDiscount))
        }
        lines.append(SummaryLine(id: "delivery", label: "Delivery", amount: delivery, readsFreeAtZero: true))
        return lines
    }

    /// The summary as the breakdown shows it: a fact for each of its lines.
    var breakdown: [Fact] {
        summary.map(\.fact)
    }

    /// Whether a line can't be bought: checkout waits until it's saved for later or removed.
    var hasUnavailable: Bool {
        items.contains { !$0.stock.isAvailable }
    }

    /// Whether a line's price changed since it was added.
    var hasPriceChanges: Bool {
        items.contains { $0.previousPrice != nil }
    }

    /// Whether the totals and the checkout bar show: once loaded, with something to buy.
    var showsTotals: Bool {
        !isLoading && !items.isEmpty
    }

    /// Whether checkout can go on: every line to buy can be bought.
    var canCheckout: Bool {
        showsTotals && !hasUnavailable
    }

    /// What the cart shows: placeholders, its lines, or the empty content.
    var phase: ContentPhase {
        if isLoading {
            return .loading
        }
        return items.isEmpty && saved.isEmpty ? .empty : .loaded
    }

    /// How many of the line with the identifier `id` are in the cart: a binding for its row's stepper.
    subscript(quantity id: String) -> Int {
        get { items.first { $0.id == id }?.quantity ?? 0 }
        set {
            guard let index = items.firstIndex(where: { $0.id == id }) else { return }
            items[index].quantity = max(1, newValue)
            settleCoupon()
        }
    }

    /// Applies the coupon's `code`: it takes its amount off from its minimum subtotal up, and anything else is turned
    /// down with its reason.
    mutating func apply(_ code: String) {
        if code.trimmingCharacters(in: .whitespaces).uppercased() != SampleShop.couponCode {
            coupon = .rejected(.invalid)
        } else if subtotal < Self.couponMinimum {
            coupon = .rejected(.notEligible)
        } else {
            coupon = .applied()
        }
    }

    /// Takes the coupon off.
    mutating func removeCoupon() {
        coupon = .unapplied
    }

    /// Moves the line with the identifier `id` out of the cart and into the lines saved for later.
    mutating func saveForLater(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        saved.insert(items.remove(at: index), at: 0)
        settleCoupon()
    }

    /// Moves the saved line with the identifier `id` back into the cart.
    mutating func moveToCart(_ id: String) {
        guard let index = saved.firstIndex(where: { $0.id == id }) else { return }
        items.append(saved.remove(at: index))
        settleCoupon()
    }

    /// Removes the line with the identifier `id`, from the cart or the lines saved for later.
    mutating func remove(_ id: String) {
        items.removeAll { $0.id == id }
        saved.removeAll { $0.id == id }
        settleCoupon()
    }

    /// Turns an applied coupon down once the subtotal falls below its minimum, so the total never counts a discount
    /// the order no longer gets.
    private mutating func settleCoupon() {
        if case .applied = coupon, subtotal < Self.couponMinimum {
            coupon = .rejected(.notEligible)
        }
    }
}

/// The cart: its lines, each with a stepper, a way to save it for later and a way to remove it; the lines saved for
/// later; how much more makes delivery free; a coupon; and every fee in the summary, over a bar to check out.
///
/// It fills the list template with ``CartRow``s, a ``Banner`` for a line sold out or a price that changed, a
/// ``ThresholdNote`` for free delivery, a ``CouponField`` and a ``PriceBreakdown`` whose lines add up to its total, and
/// an ``ActionBar`` whose Checkout waits while a line can't be bought. The coupon is never applied on its own, and no
/// fee is added after this page: what it shows is what checkout starts from.
struct CartPage: View {
    @State private var cart: CartContents
    @State private var code = ""
    @State private var isCheckingOut = false

    /// The cart in `state`.
    init(state: CartState) {
        _cart = State(initialValue: CartContents(state))
    }

    var body: some View {
        ListTemplate(phase: cart.phase) {
            Section {
                ForEach(cart.items) { item in
                    CartRow(
                        item.line,
                        quantity: $cart[quantity: item.id],
                        onSaveForLater: { cart.saveForLater(item.id) },
                        onRemove: { cart.remove(item.id) }
                    )
                }
            }
            if !cart.saved.isEmpty {
                Section {
                    ForEach(cart.saved) { item in
                        CartRow(
                            savedForLater: item.line,
                            onMoveToCart: { cart.moveToCart(item.id) },
                            onRemove: { cart.remove(item.id) }
                        )
                    }
                } header: {
                    Text(verbatim: "Saved for later")
                }
            }
        } header: {
            CartNotes(cart: cart)
        } summary: {
            if cart.showsTotals {
                CouponField(code: $code, status: cart.coupon) { typed in
                    cart.apply(typed)
                } remove: {
                    cart.removeCoupon()
                    code = ""
                }
                PriceBreakdown(
                    lines: cart.breakdown,
                    total: SampleShop.rupees(cart.total),
                    savings: cart.savings + cart.couponDiscount > 0
                        ? SampleShop.rupees(cart.savings + cart.couponDiscount)
                        : nil
                )
            }
        } bar: {
            if cart.showsTotals {
                ActionBar(
                    primary: BarAction(String("Checkout"), isEnabled: cart.canCheckout) {
                        isCheckingOut = true
                    }
                ) {
                    PriceLabel(SampleShop.rupees(cart.total), caption: Text(verbatim: "Inclusive of all taxes"))
                }
            }
        } empty: {
            EmptyState(
                Text(verbatim: "Your cart is empty"),
                systemImage: "cart",
                description: Text(verbatim: "Products you add show here, with their totals.")
            )
        }
        .navigationTitle(Text(verbatim: "Cart"))
        .navigationDestination(isPresented: $isCheckingOut) {
            CheckoutPage(cart: cart)
        }
    }
}

/// What the cart says above its lines: a line that can't be bought, a price that changed, and how much more makes
/// delivery free, in the reader's own money format.
private struct CartNotes: View {
    let cart: CartContents

    @Environment(\.locale) private var locale

    var body: some View {
        if cart.hasUnavailable {
            Banner(
                Text(verbatim: "An item in your cart is sold out"),
                message: Text(verbatim: "Save it for later or remove it to check out."),
                tone: .warning
            )
        }
        if cart.hasPriceChanges {
            Banner(
                Text(verbatim: "A price has changed since you added it"),
                message: Text(verbatim: "The line shows what it was. Check it before you check out."),
                tone: .warning
            )
        }
        if cart.showsTotals {
            ThresholdNote(Text(verbatim: freeDelivery), progress: cart.deliveryProgress)
        }
    }

    /// How much more makes delivery free, or that it is.
    private var freeDelivery: String {
        guard cart.toFreeDelivery > 0 else {
            return "Your order gets free delivery"
        }
        return "Add \(SampleShop.money(cart.toFreeDelivery, in: locale)) more for free delivery"
    }
}

#Preview("Cart") {
    PagePreview(.cart) { (state: CartState) in
        CartPage(state: state)
    }
}
