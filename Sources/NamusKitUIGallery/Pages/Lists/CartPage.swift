import NamusKitUI
import SwiftUI

/// The states the cart is shown in: three lines; a line whose price changed since it was added; a line sold out;
/// empty; loading; and a load that failed.
enum CartState: PageState {
    case lines
    case priceChanged
    case outOfStock
    case empty
    case loading
    case failed

    static let gallery = CartState.lines
}

/// The cart: its lines, each with a stepper, a way to save it for later and a way to remove it; the lines saved for
/// later; how much more makes delivery free; a coupon; and every fee in the summary, over a bar to check out.
///
/// It fills the list template with ``CartRow``s, a ``Banner`` for a line sold out or a price that changed, a
/// ``ThresholdNote`` for free delivery, a ``CouponField`` and a ``PriceBreakdown`` whose lines add up to its total, and
/// an ``ActionBar`` whose Checkout waits while a line can't be bought; a load that failed shows an ``EmptyState`` that
/// tries again. A line removed shows the kit's ``Toast``, whose Undo puts it back where it was. The coupon is never
/// applied on its own, and no fee is added after this page: what it shows is what checkout starts from. Once checkout
/// places the order, the cart lets the lines it bought go, and the outcome's Continue Shopping comes back here.
struct CartPage: View {
    @State private var cart: CartContents
    @State private var code = ""
    @State private var isCheckingOut = false

    /// The cart in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: CartState) {
        _cart = State(initialValue: CartContents(state))
    }

    /// The line removed last, for the toast that offers to put it back; the toast going lets it go.
    private var removal: Binding<CartContents.Removal?> {
        Binding {
            cart.removal
        } set: { removal in
            if removal == nil {
                cart.keepRemoved()
            }
        }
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
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your cart"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                cart.reload()
            }
        }
        .toast(item: removal) { removal in
            Toast(
                String(removal.wasSaved ? "Removed from Saved for later" : "Removed from your cart"),
                actionTitle: String("Undo")
            ) {
                cart.undoRemove()
            }
        }
        .navigationTitle(Text(verbatim: "Cart"))
        .navigationDestination(isPresented: $isCheckingOut) {
            CheckoutPage(cart: cart) {
                cart.removeOrdered()
                code = ""
            } onLeave: {
                isCheckingOut = false
            }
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
