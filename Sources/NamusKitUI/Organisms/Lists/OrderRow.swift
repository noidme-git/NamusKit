import NamusKitCore
import SwiftUI

/// An order in a list of orders: where it stands and when, then the first of its lines, each as a line of an order
/// shows, how many more it holds, and the app's own actions, such as tracking it or buying it again.
///
/// ```swift
/// ForEach(orders) { order in
///     OrderRow(order, actions: [
///         MenuAction(id: "track", "Track") { track(order) },
///         MenuAction(id: "again", "Buy again", systemImage: "arrow.clockwise") { buyAgain(order) }
///     ]) {
///         path.append(order.id)
///     }
/// }
/// ```
///
/// The status is a ``Badge`` in the app's words and tone, followed by the day it happened, as a ``TimestampText``
/// writes a date. Each line it shows is a ``CartRow`` for a line of an order, its photo and words with how many where
/// the app gives it, so a line looks the same in the list of orders as in the order itself; past the first
/// `shownLines`, "2 more" counts the rest. All of that is one button that opens the order. The app's actions follow as
/// buttons in its order and its words, which wrap onto more lines as they grow; there are none where it gives none.
/// The row draws no surface of its own, so it takes the look of the list it sits in.
///
/// - States: each status, in its tone; one line, or more than it shows; with the app's actions, or without.
/// - Interactions: a tap opens the order; the app's actions run from their buttons.
///
/// VoiceOver reads the row as a group: the button that opens the order, which reads where it stands and when first,
/// then each line it shows, then how many more, then each of the app's actions, a button of its own, which Voice
/// Control answers to by its title. The words wrap at every text size and start at the leading edge, so the row mirrors
/// in right-to-left languages; the buttons wrap onto the next line where they don't fit.
///
/// It writes to the log under "ui.order-row", at info, a person opening the order, and choosing one of the app's
/// actions, by its place, each with the order's identifier redacted. Never the status's words, a line, an amount, a
/// date or an action's words. Its lines write their own, as a line of an order does.
///
/// Don't use it for the lines of one order: those are ``CartRow``s. Don't use it to follow a delivery: that's a
/// ``ShipmentTimeline``.
///
/// - Made of: a ``Badge`` and a ``TimestampText`` in a ``FlowStack``, a ``CartRow`` for each line it shows, the count
///   in a text role, as one button, and the app's ``MenuAction``s as buttons in the ``TextButtonStyle``, in a
///   ``FlowStack``.
/// - Used by: an app's order history, purchases and bookings.
public struct OrderRow: View {
    private let order: OrderSummary
    private let shownLines: Int
    private let actions: [MenuAction]
    private let onOpen: () -> Void

    /// Creates an order's row.
    ///
    /// - Parameters:
    ///   - order: What the row shows.
    ///   - shownLines: How many of the order's lines it shows, at least one; two by default. It counts the rest.
    ///   - actions: The app's own actions on the order, such as tracking it, as buttons after it, in the order given;
    ///     none by default.
    ///   - onOpen: What a tap on the order does: open it.
    public init(
        _ order: OrderSummary,
        shownLines: Int = 2,
        actions: [MenuAction] = [],
        onOpen: @escaping () -> Void
    ) {
        self.order = order
        self.shownLines = shownLines
        self.actions = actions
        self.onOpen = onOpen
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row: the button that opens the order, then the app's actions.
    public var body: some View {
        let events = OrderRowEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            openButton(events: events)
            if !actions.isEmpty {
                buttons(events: events)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(OrderRowLook.accessibility)
    }

    /// Where the order stands and when, its first lines and how many more, as one button that opens it.
    private func openButton(events: OrderRowEvents) -> some View {
        let split = OrderRowLook.split(order.lines, showing: shownLines)
        let id = order.id
        let onOpen = onOpen
        return Button {
            OrderRowLook.open(id, events: events, onOpen: onOpen)
        } label: {
            VStack(alignment: .leading, spacing: theme.spacing.small) {
                header
                ForEach(split.shown) { line in
                    CartRow(line.line, quantity: line.quantity)
                }
                if split.hidden > 0 {
                    Text(KitWords.more(split.hidden))
                        .textRole(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                        .textMarkRoom(.vertical)
                        .viewAccessibility(OrderRowLook.moreAccessibility(split.hidden))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(OrderRowLook.openAccessibility) { (_: OrderRowLook.Open) in
            OrderRowLook.open(id, events: events, onOpen: onOpen)
        }
    }

    /// The status in its tone, then the day it happened, wrapping where they don't fit.
    private var header: some View {
        FlowStack(spacing: \.xSmall) {
            Badge(order.status, tone: order.statusTone)
            TimestampText(order.date, style: .date)
                .textRole(.caption)
        }
        .textMarkRoom(.vertical)
        .viewAccessibility(OrderRowLook.headerAccessibility)
    }

    /// The app's actions as buttons, in its order, wrapping as they grow, each read by its title.
    private func buttons(events: OrderRowEvents) -> some View {
        let actions = actions
        let id = order.id
        return FlowStack(spacing: \.small) {
            ForEach(actions) { item in
                MenuActionButton(item: item) {
                    OrderRowLook.run(item.id, in: actions, orderID: id, events: events)
                }
                .buttonStyle(TextButtonStyle())
                .viewAccessibility(OrderRowLook.actionAccessibility(item)) { (action: MenuAction.ID) in
                    OrderRowLook.run(action, in: actions, orderID: id, events: events)
                }
            }
        }
    }
}

#Preview {
    let line = CartLine(
        id: "shirt",
        title: Text(verbatim: "Cotton shirt"),
        details: Text(verbatim: "Indigo, M"),
        price: Price(amount: 499, currencyCode: "INR")
    )
    let mug = CartLine(id: "mug", title: Text(verbatim: "Steel mug"), price: Price(amount: 249, currencyCode: "INR"))
    ThemesPreview {
        OrderRow(
            OrderSummary(
                id: "order-1",
                status: Text(verbatim: "Delivered"),
                statusTone: .success,
                date: .now,
                lines: [
                    OrderSummary.Line(line, quantity: 2),
                    OrderSummary.Line(mug),
                    OrderSummary.Line(mug),
                    OrderSummary.Line(line)
                ]
            ),
            actions: [MenuAction(id: "again", String("Buy again"), systemImage: "arrow.clockwise") {}]
        ) {}
    }
    .frame(width: 360)
}
