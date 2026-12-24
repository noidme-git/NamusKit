import NamusKitUI
import SwiftUI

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

        /// What the line costs, in rupees: the product's price for each of them.
        var total: Decimal {
            product.price * Decimal(quantity)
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

    /// A line just removed, and where it was, kept so it can be put back while the page offers to undo.
    struct Removal: Equatable, Identifiable {
        /// The line, with its quantity.
        let item: Item
        /// Whether it was among the lines saved for later, rather than in the cart.
        let wasSaved: Bool
        /// Its place in its list.
        let index: Int
        /// The coupon as it stood before, which taking the line out may have turned down.
        let coupon: CouponField.Status

        /// The removal's identifier: its line's.
        var id: String {
            item.id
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
    /// The line removed last, while it can still be put back; nil once it's back, or the chance has passed.
    private(set) var removal: Removal?
    /// Where getting the cart stands.
    private var load: Load

    /// Where getting the cart stands: on its way, failed, or got.
    private enum Load: Equatable {
        case loading
        case failed
        case loaded
    }

    /// The cart as `state` shows it.
    init(_ state: CartState) {
        var items = ["p03", "p08", "p07"].map { Item(product: SampleShop.product($0)) }
        var saved = [Item(product: SampleShop.product("p16"))]
        switch state {
        case .lines, .loading, .failed:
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
        load = switch state {
        case .loading: .loading
        case .failed: .failed
        default: .loaded
        }
    }

    /// A cart of one of each of the products with the identifiers `productIDs`, in that order, with nothing saved for
    /// later and no coupon.
    init(buying productIDs: [String]) {
        items = productIDs.map { Item(product: SampleShop.product($0)) }
        saved = []
        load = .loaded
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
        available.reduce(0) { $0 + $1.total }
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
        load == .loaded && !items.isEmpty
    }

    /// Whether checkout can go on: every line to buy can be bought.
    var canCheckout: Bool {
        showsTotals && !hasUnavailable
    }

    /// What the cart shows: placeholders, its lines, the empty content, or the failure.
    var phase: ContentPhase {
        switch load {
        case .loading: .loading
        case .failed: .failed
        case .loaded: items.isEmpty && saved.isEmpty ? .empty : .loaded
        }
    }

    /// Tries a failed load again, which in the sample gets the cart; a cart that loaded has nothing to try again.
    mutating func reload() {
        guard load == .failed else { return }
        load = .loaded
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

    /// Removes the line with the identifier `id`, from the cart or the lines saved for later, and keeps it, with its
    /// place, until ``undoRemove()`` puts it back or ``keepRemoved()`` lets it go.
    mutating func remove(_ id: String) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            removal = Removal(item: items.remove(at: index), wasSaved: false, index: index, coupon: coupon)
        } else if let index = saved.firstIndex(where: { $0.id == id }) {
            removal = Removal(item: saved.remove(at: index), wasSaved: true, index: index, coupon: coupon)
        }
        settleCoupon()
    }

    /// Puts the line removed last back where it was, with its quantity, and the coupon back as it stood before, where
    /// the order still qualifies for it.
    mutating func undoRemove() {
        guard let removal else { return }
        if removal.wasSaved {
            saved.insert(removal.item, at: min(removal.index, saved.count))
        } else {
            items.insert(removal.item, at: min(removal.index, items.count))
        }
        coupon = removal.coupon
        self.removal = nil
        settleCoupon()
    }

    /// Lets go of the lines an order bought, once it's placed, and the coupon with them; the lines saved for later
    /// stay, so nothing in the cart asks people to buy what they've just bought.
    mutating func removeOrdered() {
        items.removeAll { $0.stock.isAvailable }
        coupon = .unapplied
        removal = nil
    }

    /// Lets the line removed last go, once the chance to put it back has passed.
    mutating func keepRemoved() {
        removal = nil
    }

    /// Turns an applied coupon down once the subtotal falls below its minimum, so the total never counts a discount
    /// the order no longer gets.
    private mutating func settleCoupon() {
        if case .applied = coupon, subtotal < Self.couponMinimum {
            coupon = .rejected(.notEligible)
        }
    }
}
