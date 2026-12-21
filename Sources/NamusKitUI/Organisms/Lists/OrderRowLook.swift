import NamusKitCore
import SwiftUI

/// Which of an order's lines its row shows, what VoiceOver reads of it, and what opening it or one of the app's
/// actions does.
///
/// Pure value code but ``open(_:events:onOpen:)`` and ``run(_:in:orderID:events:)``, which write what a person does to
/// the log.
enum OrderRowLook {
    /// What VoiceOver, Voice Control or a tap asks of the row: open the order.
    enum Open: Hashable, Sendable {
        /// Open the order.
        case open
    }

    /// The lines a row shows, the first `limit` of `lines`, at least one where there are any, and how many it leaves
    /// out, which it counts.
    static func split(
        _ lines: [OrderSummary.Line],
        showing limit: Int
    ) -> (shown: ArraySlice<OrderSummary.Line>, hidden: Int) {
        let shown = lines.prefix(max(limit, 1))
        return (shown, lines.count - shown.count)
    }

    /// What VoiceOver hears of the row: a group, the button that opens the order, then each of the app's actions.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the button that opens the order: its parts, read as the system reads a button's label,
    /// and its activation, which opens it.
    static let openAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Open.open))

    /// What VoiceOver hears of where the order stands and when: one element, read before the lines, which a line of an
    /// order reads with a priority of its own.
    static let headerAccessibility = ViewAccessibility(
        element: .combined,
        sortPriority: CartRowLook.wordsAccessibility.sortPriority + 1
    )

    /// What VoiceOver hears of the count of the lines the row leaves out, `hidden` of them: "2 more", read after the
    /// lines.
    static func moreAccessibility(_ hidden: Int) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.kit(KitWords.more(hidden))))
    }

    /// What VoiceOver hears of the app's action `item`: its title, as a button, which Voice Control answers to.
    /// Activating it runs the action through the row, as a tap does, so it's written alike.
    static func actionAccessibility(_ item: MenuAction) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(item.title)),
            activation: ViewAccessibility.ActionValue(item.id),
            inputLabels: [.given(item.title)]
        )
    }

    /// Opens the order `id`, written to `events` first, its identifier redacted.
    @MainActor
    static func open(_ id: String, events: OrderRowEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// Runs the app's action `id` among `actions` on the order `orderID`, written to `events` first by its place, the
    /// order's identifier redacted; nothing where the actions no longer hold it, so actions that changed never run one
    /// in place of another.
    @MainActor
    static func run(_ id: MenuAction.ID, in actions: [MenuAction], orderID: String, events: OrderRowEvents) {
        guard let index = actions.firstIndex(where: { $0.id == id }) else { return }
        events.actionTapped(index: index, id: orderID)
        actions[index].perform()
    }
}

/// What an order's row writes to the log, under "ui.order-row": a person opening the order, and choosing one of the
/// app's actions, by its place, each with the order's identifier redacted. Never the status's words, a line, an
/// amount, a date or an action's words.
struct OrderRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.order-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the order `id`.
    func opened(id: String) {
        log.info("opened order=\(redacted: id)")
    }

    /// A person chose the app's action at `index`, from 0, on the order `id`.
    func actionTapped(index: Int, id: String) {
        log.info("actionTapped index=\(index) order=\(redacted: id)")
    }
}
