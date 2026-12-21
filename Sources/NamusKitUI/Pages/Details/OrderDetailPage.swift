import SwiftUI

/// The states an order's page is shown in: placed, and not shipped yet; shipped; out for delivery; a delivery that
/// failed at the door, to be tried again; delivered, its items returnable for a week; cancelled before it shipped, its
/// refund on its way; a return asked for, its pickup booked; loading; and a load that failed.
enum OrderDetailState: PageState {
    case placed
    case shipped
    case outForDelivery
    case deliveryAttempted
    case delivered
    case cancelled
    case returnRequested
    case loading
    case failed

    static let gallery = OrderDetailState.shipped
}

/// An order's page: how far it has come, what's in it, where it goes and what it cost, over what can still be done
/// with it.
///
/// It fills the detail template with a ``ShipmentTimeline`` whose heading says when the order arrives, arrived or what
/// happened instead, with the items' photos, a problem at the door where a delivery failed, and "Need help?", which
/// opens the app's help; the items as ``ListRow``s with their quantity and price, as checkout's review shows them; the
/// ``AddressCard`` it goes to; and a ``PriceBreakdown`` of what checkout charged, every fee a line of its own. Its
/// ``ActionBar`` offers what the order allows: cancelling, until it ships, and returning the items, for a week after
/// delivery, the last day said beside the button. Each asks first and says what happens to the money. A real return
/// asks which items and why, on its own steps; the sample returns them all.
struct OrderDetailPage: View {
    @State private var order: PlacedOrder
    @State private var isConfirmingCancel = false
    @State private var isConfirmingReturn = false
    @State private var isShowingHelp = false

    @Environment(\.locale) private var locale

    /// The page in `state`, looked at `now`: the sample's moment by default. The state sets the page up once, as it
    /// opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: OrderDetailState, now: Date = SampleShop.moment) {
        _order = State(initialValue: PlacedOrder(state, now: now))
    }

    var body: some View {
        DetailTemplate(phase: order.phase) {
            Section {
                ShipmentTimeline(order.stages, arrival: Text(verbatim: arrival), items: photos) {
                    isShowingHelp = true
                }
            }
            Section {
                ForEach(order.contents.items) { item in
                    ListRow(
                        Text(verbatim: item.product.name),
                        subtitle: Text(verbatim: "Quantity \(item.quantity)"),
                        trailing: { PriceText(SampleShop.rupees(item.product.price * Decimal(item.quantity))) }
                    )
                }
            } header: {
                Text(verbatim: "Items")
            }
            if let address = order.contents.address {
                Section {
                    AddressCard(address)
                } header: {
                    Text(verbatim: "Delivery address")
                }
            }
            Section {
                PriceBreakdown(lines: order.contents.breakdown, total: SampleShop.rupees(order.contents.total))
                if let method = order.contents.method {
                    ListRow(Text(verbatim: "Paid by \(method.title)"))
                }
            } header: {
                Text(verbatim: "Payment")
            }
        } header: {
            OrderDetailHeader(placedAt: order.placedAt)
        } bar: {
            if order.canCancel {
                ActionBar(primary: BarAction(String("Cancel Order"), role: .destructive) {
                    isConfirmingCancel = true
                })
            } else if order.canReturn, let deadline = order.returnDeadline {
                ActionBar(primary: BarAction(String("Return Items")) { isConfirmingReturn = true }) {
                    Text(verbatim: "Returnable until \(OrderDates.day(deadline, in: locale))")
                        .textRole(.secondary)
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this order"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                order.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Order details"))
        .confirmationDialog(
            Text(verbatim: "Cancel this order?"),
            isPresented: $isConfirmingCancel,
            titleVisibility: .visible
        ) {
            Button(String("Cancel Order"), role: .destructive) {
                order.cancel()
            }
            Button(String("Keep Order"), role: .cancel) {}
        } message: {
            Text(verbatim: "What you paid goes back to your \(order.paidWith) within five days.")
        }
        .confirmationDialog(
            Text(verbatim: "Return all items?"),
            isPresented: $isConfirmingReturn,
            titleVisibility: .visible
        ) {
            Button(String("Request Return")) {
                order.requestReturn()
            }
            Button(String("Keep Items"), role: .cancel) {}
        } message: {
            Text(verbatim: "A courier collects them from your door tomorrow. Your refund follows once they reach us.")
        }
        .sheet(isPresented: $isShowingHelp) {
            OrderHelp()
        }
    }

    /// The tracking's heading, its date as the reader's locale writes it.
    private var arrival: String {
        switch order.arrival {
        case .expected(let date): "Arriving \(OrderDates.day(date, in: locale))"
        case .delivered(let date): "Delivered on \(OrderDates.day(date, in: locale))"
        case .cancelled(let date): "Cancelled on \(OrderDates.day(date, in: locale))"
        case .pickup(let date): "Pickup on \(OrderDates.day(date, in: locale))"
        }
    }

    /// The items' photos, each named by its product, as the tracking shows them.
    private var photos: [ImageReference] {
        order.contents.items.map { item in
            ImageReference(id: item.product.id, accessibilityLabel: Text(verbatim: item.product.name))
        }
    }
}

/// The order's dates as its page writes them in its own sentences: the weekday, the day and the month, in the
/// reader's locale.
enum OrderDates {
    /// `date` as the order's page writes it, in `locale`.
    static func day(_ date: Date, in locale: Locale) -> String {
        date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(locale))
    }
}

/// The top of an order's page: its number, to copy, and when it was placed.
private struct OrderDetailHeader: View {
    let placedAt: Date

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            CopyableText(SampleShop.orderNumber, label: Text(verbatim: "Order number"))
            Text(verbatim: "Placed on \(OrderDates.day(placedAt, in: locale))")
                .textRole(.secondary)
        }
    }
}

/// A stand-in for the app's help with an order, which stays in the app: who answers, and when, and a way out.
struct OrderHelp: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            EmptyState(
                Text(verbatim: "We're here to help"),
                systemImage: "questionmark.bubble",
                description: Text(verbatim: "Our team answers questions about orders every day, from 8 am to 10 pm.")
            )
            .navigationTitle(Text(verbatim: "Help with this order"))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(String("Close")) {
                        dismiss()
                    }
                }
            }
        }
    }
}

#Preview("Order detail") {
    PagePreview(.orderDetail) { (state: OrderDetailState) in
        OrderDetailPage(state: state)
    }
}
