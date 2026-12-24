import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Checkout: its three steps and when each lets people go on, pay on delivery turned off over its limit, every fee
/// shown before the order is placed, an add-on that starts off, a stored balance and an offer that pay part of it, the
/// details a way to pay opens, what it writes, and its drawing in both directions.
@MainActor
struct CheckoutPageTests {
    @Test("It starts at the address, with the default one chosen, and goes on once a deliverable one is")
    func address() throws {
        var order = CheckoutOrder(.address)
        #expect(order.step == 0)
        #expect(order.addressID == SampleShop.addresses.first(where: \.isDefault)?.id)
        #expect(order.canContinue)
        let away = try #require(SampleShop.addresses.first { !SampleShop.delivers(to: $0.postalCode) })
        #expect(order.reason(for: away) != nil)
        order.addressID = away.id
        #expect(!order.canContinue, "an address that isn't delivered to can't be gone on from")
    }

    @Test("Each step shows as done, current or to come, and only a step that's done can be gone back to")
    func steps() {
        var order = CheckoutOrder(.payment)
        #expect(order.steps.map(\.status) == [.complete, .current, .upcoming])
        order.goBack(to: "review")
        #expect(order.step == 1)
        order.goBack(to: "address")
        #expect(order.step == 0)
        #expect(order.steps.map(\.status) == [.current, .upcoming, .upcoming])
    }

    @Test("Going on before a way to pay is chosen says what's missing, until one is")
    func missingWayToPay() {
        var order = CheckoutOrder(.payOnDeliveryUnavailable)
        #expect(!order.canContinue)
        #expect(!order.showsMissing, "nothing is said before people try to go on")
        order.tryToContinue()
        #expect(order.showsMissing)
        order.goBack(to: "address")
        #expect(!order.showsMissing, "the address step has nothing missing")
        order.step = 1
        #expect(order.showsMissing, "back on the step, it still says so")
        order.methodID = "bankApp"
        #expect(!order.showsMissing)
        #expect(order.canContinue)
        var ready = CheckoutOrder(.payment)
        ready.tryToContinue()
        #expect(!ready.showsMissing, "a step with its choice made has nothing to say")
    }

    @Test("Pay on delivery is turned off, with its reason, for an order over its limit, and only then")
    func payOnDeliveryLimit() throws {
        let method = try #require(SampleShop.paymentMethods.first { $0.isPayOnDelivery })
        let large = CheckoutOrder(.payOnDeliveryUnavailable)
        #expect(large.subtotal > CheckoutOrder.payOnDeliveryLimit)
        #expect(!large.allows(method))
        #expect(large.reason(for: method, in: Locale(identifier: "en_IN")) != nil)
        for other in SampleShop.paymentMethods where !other.isPayOnDelivery {
            #expect(large.allows(other))
            #expect(large.reason(for: other, in: Locale(identifier: "en_IN")) == nil)
        }
        let small = CheckoutOrder(.payment)
        #expect(small.allows(method))
    }

    @Test("Every fee is in the summary before the order is placed: delivery, paying on delivery and gift wrap")
    func fees() throws {
        var order = CheckoutOrder(.payment)
        #expect(order.breakdown.map(\.id) == ["items", "discount", "delivery"])
        #expect(order.total == order.subtotal + order.delivery)
        let method = try #require(SampleShop.paymentMethods.first { $0.isPayOnDelivery })
        order.methodID = method.id
        #expect(order.breakdown.map(\.id) == ["items", "discount", "delivery", "paymentFee"])
        #expect(order.total == order.subtotal + order.delivery + (method.fee ?? 0))
        #expect(order.summary.reduce(0) { $0 + $1.amount } == order.total)
    }

    @Test("Checkout's order is the cart it opens from: its coupon, quantities and lines, then checkout's own fees")
    func fromTheCart() throws {
        var cart = CartContents(.lines)
        cart.apply(SampleShop.couponCode)
        cart[quantity: "p08"] = 3
        cart.remove("p03")
        var order = CheckoutOrder(cart: cart)
        #expect(order.total == cart.total)
        #expect(order.summary == cart.summary)
        #expect(order.breakdown.map(\.id).contains("coupon"), "the coupon the cart applied stays a line")
        #expect(order.items.map(\.id) == ["p08", "p07"])
        #expect(order.items.first?.quantity == 3)
        let method = try #require(SampleShop.paymentMethods.first { $0.isPayOnDelivery })
        order.methodID = method.id
        order.giftWrap = true
        #expect(order.summary == cart.summary + [
            SummaryLine(id: "paymentFee", label: "\(method.title) fee", amount: method.fee ?? 0),
            SummaryLine(id: "giftWrap", label: "Gift wrap", amount: CheckoutOrder.giftWrapFee)
        ])
        #expect(order.total == cart.total + (method.fee ?? 0) + CheckoutOrder.giftWrapFee)
    }

    @Test("Gift wrap starts off, and once chosen its fee is a line of its own")
    func giftWrap() {
        var order = CheckoutOrder(.review)
        #expect(!order.giftWrap)
        let before = order.total
        order.giftWrap = true
        #expect(order.breakdown.map(\.id).contains("giftWrap"))
        #expect(order.total == before + CheckoutOrder.giftWrapFee)
    }

    @Test("The order is placed only from the last step, with every step's choice made, and only once")
    func placing() {
        var order = CheckoutOrder(.payment)
        #expect(!order.canPlace)
        order.place()
        #expect(!order.isPlaced)
        order.step = 2
        #expect(order.canPlace)
        order.place()
        #expect(order.isPlaced)
        #expect(!order.canPlace, "once placed, going back to the review can't place it again")
    }

    @Test("The gift card's balance starts off; turned on, it pays what it can as a line of its own, the rest to pay")
    func storedBalance() {
        var order = CheckoutOrder(.payment)
        #expect(!order.usesBalance, "nothing that pays is chosen for a person")
        #expect(order.balanceApplied == 0)
        #expect(order.total == 1_396)
        order.usesBalance = true
        #expect(order.balanceApplied == 500)
        #expect(order.total == 896, "what's left to pay another way")
        #expect(order.breakdown.map(\.id) == ["items", "discount", "delivery", "balance"])
        #expect(order.summary.reduce(0) { $0 + $1.amount } == order.total)
        #expect(CheckoutOrder(.balanceApplied).usesBalance)
    }

    @Test("An offer applied comes off as a line of its own, one offer at a time, and removing it puts the total back")
    func offerApplied() {
        var order = CheckoutOrder(.payment)
        #expect(order.offerID == nil, "no offer is applied until a person applies one")
        order.apply(offer: "firstOrder")
        #expect(order.offerID == "firstOrder")
        #expect(order.total == 1_246)
        #expect(order.breakdown.map(\.id) == ["items", "discount", "delivery", "offer"])
        #expect(order.summary.reduce(0) { $0 + $1.amount } == order.total)
        order.removeOffer()
        #expect(order.offerID == nil)
        #expect(order.total == 1_396)
        var large = CheckoutOrder(.payOnDeliveryUnavailable)
        large.apply(offer: "firstOrder")
        large.apply(offer: "bigOrder")
        #expect(large.offerID == "bigOrder", "the second offer takes the first one's place")
        #expect(large.total == 5_098)
        #expect(CheckoutOrder(.offerApplied).offerID == "firstOrder")
    }

    @Test("An offer the order is short of says so, with how far the order is towards it, and can't be applied")
    func offerOutOfReach() throws {
        let english = Locale(identifier: "en_IN")
        var order = CheckoutOrder(.payment)
        let short = try #require(order.offers(in: english).first { $0.id == "bigOrder" })
        guard case .ineligible(_, let progress?) = short.status else {
            Issue.record("an offer out of reach shows its reason and progress: \(short.status)")
            return
        }
        #expect(abs(progress - 0.449) < 0.001, "1,347 of 2,999")
        order.apply(offer: "bigOrder")
        #expect(order.offerID == nil)
        #expect(order.offers(in: english).map(\.status) == [.applicable, short.status])
        order.apply(offer: "firstOrder")
        #expect(order.offers(in: english).first?.status == .applied)
        let large = CheckoutOrder(.payOnDeliveryUnavailable)
        #expect(large.offers(in: english).map(\.status) == [.applicable, .applicable])
    }

    @Test("The bank app opens a field for its ID, a card one for its security code, and other ways to pay open nothing")
    func paymentDetails() {
        let details = SampleShop.paymentMethods.map(CheckoutPaymentDetail.init(for:))
        #expect(details == [.paymentID, .securityCode, nil, nil])
        #expect(CheckoutOrder(.cardChosen).methodID == "card")
        #expect(CheckoutOrder(.payment).methodID == "bankApp")
    }

    @Test("The payment ID typed is the order's, so it's still there after going on to the review and back")
    func paymentIDKept() {
        var order = CheckoutOrder(.payment)
        #expect(order.paymentID.isEmpty, "nothing is typed for a person")
        order.paymentID = "me@bank"
        order.step = 2
        order.goBack(to: "payment")
        #expect(order.step == 1)
        #expect(order.paymentID == "me@bank")
    }

    @Test(
        "Each state is drawn as its step, under the step's headings, and nothing written carries the shop's words",
        arguments: CheckoutState.allCases
    )
    func states(state: CheckoutState) {
        let entries = PageChecks.entries(of: NavigationStack { CheckoutPage(state: state) })
        let written = PageChecks.written(entries, in: StepFlowTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + ["1347", "1,347", "1396"])
        let applied = AppliedAccessibilityReading.values(
            in: CheckoutPage(state: state).frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
        )
        let choices = ["Deliver to", "Pay with"].filter { title in
            applied.contains(ChoiceGroupLook.accessibility(title: Text(verbatim: title)))
        }
        let sections = applied.count { $0 == SectionHeaderLook.titleAccessibility }
        let fields = ["Payment ID", "Security code"].filter { label in
            let input = FormFieldLook.inputAccessibility(label: Text(verbatim: label), isRequired: false, error: nil)
            return applied.contains(input)
        }
        let balanceRow = SelectionMarkToggleLook.accessibility(isOn: CheckoutOrder(state).usesBalance)
        switch state {
        case .address:
            #expect(choices == ["Deliver to"])
            #expect(sections == 0)
            #expect(fields.isEmpty)
        case .payment, .payOnDeliveryUnavailable, .balanceApplied, .offerApplied, .cardChosen:
            #expect(choices == ["Pay with"])
            #expect(sections == 1, "the offers, under their heading")
            #expect(applied.contains(balanceRow), "the gift card's balance, as a toggle on or off")
            switch state {
            case .cardChosen: #expect(fields == ["Security code"], "the card chosen, with room for its code")
            case .payOnDeliveryUnavailable: #expect(fields.isEmpty, "no way to pay chosen, so nothing open")
            default: #expect(fields == ["Payment ID"], "the bank app chosen, its ID's field open")
            }
        case .review:
            #expect(choices.isEmpty)
            #expect(sections == 3, "Deliver to, Payment and Items, each a heading")
        }
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: CheckoutState.allCases
    )
    func draws(state: CheckoutState) throws {
        try PhoneScreen.expectDraws(CheckoutPage(state: state))
    }

    @Test("Checkout is drawn in its template's frame, a container, and its bar's total is one element")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: CheckoutPage(state: .payment).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ActionBarLook.summaryAccessibility))
    }
}
