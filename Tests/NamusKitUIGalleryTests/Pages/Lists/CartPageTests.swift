import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The cart: its totals and every fee in them, the way to free delivery, a coupon, lines saved for later, a line
/// that's sold out, what it writes, and its drawing in both directions.
@MainActor
struct CartPageTests {
    @Test("Three lines add up, with what's saved on the MRP, the delivery fee, and what's left to free delivery")
    func totals() {
        let cart = CartContents(.lines)
        #expect(cart.items.count == 3)
        #expect(cart.subtotal == 1_347)
        #expect(cart.savings == 400)
        #expect(cart.delivery == CartContents.deliveryFee)
        #expect(cart.total == 1_347 + CartContents.deliveryFee)
        #expect(cart.toFreeDelivery == CartContents.freeDeliveryFrom - 1_347)
        #expect(abs(cart.deliveryProgress - 1_347.0 / 1_499.0) < 0.000_1)
        #expect(cart.breakdown.map(\.id) == ["items", "discount", "delivery"])
    }

    @Test("A quantity changed changes the totals, and past the threshold delivery is free")
    func quantity() throws {
        var cart = CartContents(.lines)
        let bottle = try #require(cart.items.first { $0.product.name == "Steel water bottle" })
        cart[quantity: bottle.id] = 2
        #expect(cart[quantity: bottle.id] == 2)
        #expect(cart.subtotal == 1_347 + bottle.product.price)
        #expect(cart.delivery == 0)
        #expect(cart.toFreeDelivery == 0)
        #expect(cart.deliveryProgress == 1)
    }

    /// Checkout's review and the order's page each worked out a line's cost for themselves, beside the cart's own.
    @Test("A line costs its price for each of them, as checkout and the order list it, and the subtotal adds them")
    func lineTotal() throws {
        var cart = CartContents(.lines)
        let bottle = try #require(cart.items.first { $0.product.name == "Steel water bottle" })
        #expect(bottle.total == 549)
        cart[quantity: bottle.id] = 3
        #expect(cart.items.first { $0.id == bottle.id }?.total == 1_647)
        #expect(cart.subtotal == 1_347 + 2 * bottle.product.price)
    }

    @Test("The coupon's code takes its amount off; a code that isn't known is turned down in plain words")
    func coupon() {
        var cart = CartContents(.lines)
        cart.apply(SampleShop.couponCode)
        #expect(cart.coupon == .applied(message: nil))
        #expect(cart.total == 1_347 + CartContents.deliveryFee - CartContents.couponAmount)
        #expect(cart.breakdown.map(\.id) == ["items", "discount", "coupon", "delivery"])
        cart.removeCoupon()
        #expect(cart.coupon == .unapplied)
        cart.apply("NOTACODE")
        #expect(cart.total == 1_347 + CartContents.deliveryFee)
        guard case .rejected(.invalid, _) = cart.coupon else {
            Issue.record("an unknown code isn't turned down as not valid: \(cart.coupon)")
            return
        }
    }

    @Test("A coupon applied over its minimum is turned down once lines removed take the subtotal under it")
    func couponFallsUnderItsMinimum() {
        var cart = CartContents(.lines)
        #expect(cart.subtotal == 1_347)
        cart.apply(SampleShop.couponCode)
        #expect(cart.coupon == .applied(message: nil))
        // The bottle, at 549, leaves 798: under the coupon's minimum.
        cart.remove("p07")
        #expect(cart.subtotal < CartContents.couponMinimum)
        guard case .rejected(.notEligible, _) = cart.coupon else {
            Issue.record("a coupon the order no longer qualifies for stays applied: \(cart.coupon)")
            return
        }
        #expect(cart.total == cart.subtotal + cart.delivery, "the total counts no discount the order doesn't get")
    }

    @Test("The coupon's code is turned down as not eligible for a subtotal under its minimum")
    func couponUnderItsMinimum() {
        var cart = CartContents(.lines)
        cart.saveForLater("p07")
        #expect(cart.subtotal < CartContents.couponMinimum)
        cart.apply(SampleShop.couponCode)
        guard case .rejected(.notEligible, _) = cart.coupon else {
            Issue.record("a coupon under its minimum isn't turned down as not eligible: \(cart.coupon)")
            return
        }
        #expect(cart.total == cart.subtotal + cart.delivery)
    }

    @Test("The summary's amounts add up to the total, with the coupon off and applied", arguments: CartState.allCases)
    func summaryAddsUp(state: CartState) {
        var cart = CartContents(state)
        #expect(cart.summary.reduce(0) { $0 + $1.amount } == cart.total)
        cart.apply(SampleShop.couponCode)
        #expect(cart.summary.reduce(0) { $0 + $1.amount } == cart.total)
        #expect(cart.breakdown.map(\.id) == cart.summary.map(\.id), "the facts shown are the summary's lines")
    }

    @Test("Undo puts a removed line back in its place, with its quantity and the coupon its removal turned down")
    func undoRemove() {
        var cart = CartContents(.lines)
        cart.apply(SampleShop.couponCode)
        cart[quantity: "p08"] = 2
        let total = cart.total
        // Two mugs at 349 out of 1,696 leave 998: under the coupon's minimum.
        cart.remove("p08")
        #expect(cart.removal?.id == "p08")
        guard case .rejected(.notEligible, _) = cart.coupon else {
            Issue.record("taking the mugs out kept a coupon the order no longer qualifies for: \(cart.coupon)")
            return
        }
        cart.undoRemove()
        #expect(cart.items.map(\.id) == ["p03", "p08", "p07"], "back in its place")
        #expect(cart[quantity: "p08"] == 2)
        #expect(cart.coupon == .applied(message: nil))
        #expect(cart.total == total)
        #expect(cart.removal == nil)
    }

    @Test("Undo puts a line removed from those saved for later back among them; one let go stays gone")
    func undoRemoveSaved() {
        var cart = CartContents(.lines)
        cart.remove("p16")
        #expect(cart.saved.isEmpty)
        cart.undoRemove()
        #expect(cart.saved.map(\.id) == ["p16"])
        cart.remove("p03")
        cart.keepRemoved()
        cart.undoRemove()
        #expect(!cart.items.contains { $0.id == "p03" })
    }

    @Test("An order placed takes its lines and the coupon out of the cart, and leaves the lines saved for later")
    func ordered() {
        var cart = CartContents(.lines)
        cart.apply(SampleShop.couponCode)
        cart.removeOrdered()
        #expect(cart.items.isEmpty)
        #expect(cart.coupon == .unapplied)
        #expect(cart.saved.map(\.id) == ["p16"])
        #expect(!cart.showsTotals, "nothing left to check out")
    }

    @Test("A price that changed since the line was added shows what it was")
    func priceChanged() throws {
        let cart = CartContents(.priceChanged)
        let changed = try #require(cart.items.first { $0.previousPrice != nil })
        #expect(changed.line.previousPrice != nil)
        #expect(changed.previousPrice != changed.product.price)
    }

    @Test("A sold-out line keeps checkout from going on until it's saved for later or removed")
    func soldOut() throws {
        var cart = CartContents(.outOfStock)
        #expect(cart.hasUnavailable)
        #expect(!cart.canCheckout)
        let soldOut = try #require(cart.items.first { !$0.stock.isAvailable })
        let available = cart.items.filter(\.stock.isAvailable)
        #expect(cart.subtotal == available.reduce(0) { $0 + $1.product.price * Decimal($1.quantity) })
        cart.saveForLater(soldOut.id)
        #expect(cart.canCheckout)
        #expect(cart.saved.contains { $0.id == soldOut.id })
        cart.moveToCart(soldOut.id)
        #expect(cart.items.contains { $0.id == soldOut.id })
        cart.remove(soldOut.id)
        #expect(!cart.items.contains { $0.id == soldOut.id })
        #expect(cart.canCheckout)
    }

    @Test("An empty cart shows the empty content; loading shows placeholders")
    func phases() {
        #expect(CartContents(.lines).phase == .loaded)
        #expect(CartContents(.empty).phase == .empty)
        #expect(CartContents(.loading).phase == .loading)
    }

    @Test("A failed load shows no totals and can be tried again, then shows the cart's lines and totals")
    func reload() {
        var cart = CartContents(.failed)
        #expect(cart.phase == .failed)
        #expect(!cart.showsTotals, "no totals or Checkout over the failure")
        cart.reload()
        #expect(cart.phase == .loaded)
        #expect(cart.showsTotals)
        #expect(cart.items == CartContents(.lines).items)
        var loaded = CartContents(.lines)
        loaded.reload()
        #expect(loaded == CartContents(.lines), "a cart that loaded has nothing to try again")
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the shop's words", arguments: [
        (CartState.lines, "appeared phase=loaded"),
        (.priceChanged, "appeared phase=loaded"),
        (.outOfStock, "appeared phase=loaded"),
        (.empty, "appeared phase=empty"),
        (.loading, "appeared phase=loading"),
        (.failed, "appeared phase=failed")
    ])
    func states(state: CartState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { CartPage(state: state) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + ["1347", "1,347", "1396"])
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: CartState.allCases)
    func draws(state: CartState) throws {
        try PhoneScreen.expectDraws(CartPage(state: state))
    }

    @Test("The cart is drawn in its template's frame, a container, and its bar's total is one element")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: CartPage(state: .lines).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ActionBarLook.summaryAccessibility))
    }
}
