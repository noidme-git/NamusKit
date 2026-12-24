import NamusKitUI
import SwiftUI

/// The states an order's outcome is shown in: its payment received; its payment failed; its payment not settled yet;
/// and the order placed, to be paid for on delivery.
enum OutcomeState: PageState {
    case paymentSucceeded
    case paymentFailed
    case paymentPending
    case orderPlaced

    static let gallery = OutcomeState.orderPlaced
}

/// Where an order's payment stands, as the shop tells the page: a pending payment settles only once the shop has
/// checked it enough times to say it's paid, and a failed one tried again is pending, never paid.
struct OutcomeProgress: Equatable {
    /// How many of the shop's checks a pending payment takes to settle, in the sample.
    static let checksToSettle = 2

    /// Where the payment stands.
    private(set) var state: OutcomeState
    private var checks = 0

    /// The outcome in `state`.
    init(_ state: OutcomeState) {
        self.state = state
    }

    /// The status the outcome shows: success once the shop says so, and never before.
    var status: OutcomeStatus {
        switch state {
        case .paymentSucceeded, .orderPlaced: .success
        case .paymentFailed: .failure
        case .paymentPending: .pending
        }
    }

    /// Whether the outcome asks the shop again while it shows: only while the payment is pending.
    var refreshes: Bool {
        state == .paymentPending
    }

    /// Takes in one of the shop's checks of a pending payment, which settles as paid after ``checksToSettle``.
    mutating func checked() {
        guard state == .paymentPending else { return }
        checks += 1
        if checks >= Self.checksToSettle {
            state = .paymentSucceeded
        }
    }

    /// Tries a failed payment again: it's pending until the shop checks it.
    mutating func retry() {
        guard state == .paymentFailed else { return }
        state = .paymentPending
        checks = 0
    }
}

/// An order's outcome: whether its payment went through, failed or is still being checked, or that it was placed to
/// be paid for on delivery, with its number to copy, its amount and how it's paid for, over what to do next.
///
/// It fills the outcome template with the status the shop gives and no other: a pending payment refreshes on the
/// template's clock until the shop settles it, and is never shown as paid before. A failed payment can be tried again;
/// nothing on a pending one asks people to pay twice. The order's number is a ``CopyableText``, the amount, the way
/// to pay and the date are ``FactRow``s, and the actions are an ``ActionBar``: Continue Shopping leaves the whole flow
/// through the closure the flow's start gives, and shows only where there is one.
struct OutcomePage: View {
    private let order: CheckoutOrder
    private let onLeave: (() -> Void)?
    @State private var progress: OutcomeProgress

    @Environment(\.locale) private var locale

    /// The outcome of `order` in `state`: by default the cart's three lines, paid for on delivery where the order was
    /// placed so. `onLeave` closes the flow the outcome ends, from Continue Shopping; without it, there's no Continue
    /// Shopping. The state sets the page up once, as it opens; the shell draws a state it switches to afresh, with
    /// `.id(state)`.
    init(state: OutcomeState, order: CheckoutOrder? = nil, onLeave: (() -> Void)? = nil) {
        self.order = order ?? Self.sampleOrder(for: state)
        self.onLeave = onLeave
        _progress = State(initialValue: OutcomeProgress(state))
    }

    var body: some View {
        OutcomeTemplate(
            title,
            status: progress.status,
            detail: Text(verbatim: detail),
            facts: {
                CopyableText(SampleShop.orderNumber, label: Text(verbatim: "Order number"))
                ForEach(Self.facts(of: order, in: locale)) { fact in
                    FactRow(fact)
                }
            },
            bar: {
                if progress.state == .paymentFailed {
                    ActionBar(primary: BarAction(String("Try Again")) { progress.retry() }, secondary: leave)
                } else if let leave {
                    ActionBar(primary: leave)
                }
            },
            refresh: refresh
        )
    }

    /// The facts under the order's number: the amount, the way it's paid for where one was chosen, and the day, as
    /// `locale` writes it.
    static func facts(of order: CheckoutOrder, in locale: Locale) -> [Fact] {
        var facts = [Fact(id: "amount", label: Text(verbatim: "Amount"), value: .shown(SampleShop.amount(order.total)))]
        if let method = order.method {
            facts.append(Fact(
                id: "method",
                label: Text(verbatim: "Payment"),
                value: .shown(Text(verbatim: method.title))
            ))
        }
        facts.append(Fact(
            id: "date",
            label: Text(verbatim: "Date"),
            value: .shown(Text(verbatim: OrderDates.day(SampleShop.moment, in: locale)))
        ))
        return facts
    }

    /// Continue Shopping, which leaves the flow; nil where there's nowhere to leave to.
    private var leave: BarAction? {
        guard let onLeave else { return nil }
        return BarAction(String("Continue Shopping"), action: onLeave)
    }

    /// What the template runs while the payment is pending: one more of the shop's checks; nil once it's settled.
    private var refresh: (@MainActor () async -> Void)? {
        guard progress.refreshes else { return nil }
        return { progress.checked() }
    }

    /// What the outcome is called, in the shop's words for where the order stands.
    private var title: String {
        switch progress.state {
        case .paymentSucceeded: "Payment received"
        case .paymentFailed: "Payment failed"
        case .paymentPending: "Waiting for your bank"
        case .orderPlaced: "Order placed"
        }
    }

    /// What happens next, or why it failed and what to do about it.
    private var detail: String {
        switch progress.state {
        case .paymentSucceeded:
            "Your order is confirmed. We've sent the receipt to your email."
        case .paymentFailed:
            "Your bank turned the payment down and no money was taken. Try again, or pay another way."
        case .paymentPending:
            "Your bank hasn't confirmed the payment yet. This page updates by itself, so there's no need to pay again."
        case .orderPlaced:
            "Pay when it arrives, in cash or by bank app. We'll message you when it ships."
        }
    }

    /// The order the gallery's outcome is for: the cart's three lines, paid for on delivery where it was placed so.
    private static func sampleOrder(for state: OutcomeState) -> CheckoutOrder {
        var order = CheckoutOrder(.review)
        if state == .orderPlaced {
            order.methodID = SampleShop.paymentMethods.first(where: \.isPayOnDelivery)?.id
        }
        return order
    }
}

#Preview("Outcome") {
    PagePreview(.outcome) { (state: OutcomeState) in
        OutcomePage(state: state)
    }
}
