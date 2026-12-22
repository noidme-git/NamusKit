import NamusKitCore
import SwiftUI

/// What a bundle picker's rows hold, what a toggle and Add do, and what VoiceOver hears of it.
///
/// Pure value code but ``toggle(_:isOn:in:chosen:events:)`` and ``add(work:count:events:)``, which write to the log.
enum BundlePickerLook {
    /// Whether the row at `index` among `items`, the viewed item first, is in the bundle: the viewed item always is; a
    /// suggestion is while `chosen` holds it, and never while it can't be bought, whatever `chosen` holds.
    static func isChosen(at index: Int, in items: [ProductSummary], chosen: Set<ProductSummary.ID>) -> Bool {
        guard index > 0 else { return true }
        return canChoose(at: index, in: items) && chosen.contains(items[index].id)
    }

    /// Whether a person can choose the row at `index` among `items`, or take it out: a suggestion that can be bought.
    /// The viewed item, first, is always in, so its row can't be changed.
    static func canChoose(at index: Int, in items: [ProductSummary]) -> Bool {
        index > 0 && items.indices.contains(index) && items[index].stock.isAvailable
    }

    /// The identifiers in `chosen` that can't be in the bundle among `items`, the viewed item first: a suggestion that
    /// can't be bought, the viewed item's own, which is always in, and one that isn't among them. The picker takes
    /// these out of the app's `chosen`, so the total and the words the app works out from it follow the rows.
    static func unchoosable(
        in chosen: Set<ProductSummary.ID>,
        among items: [ProductSummary]
    ) -> Set<ProductSummary.ID> {
        let choosable = items.indices.filter { canChoose(at: $0, in: items) }.map { items[$0].id }
        return chosen.subtracting(choosable)
    }

    /// How many items Add adds: the viewed item and each suggestion in the bundle.
    static func count(of items: [ProductSummary], chosen: Set<ProductSummary.ID>) -> Int {
        items.indices.filter { isChosen(at: $0, in: items, chosen: chosen) }.count
    }

    /// Puts the suggestion `id` in the bundle, or takes it out, as `isOn` says, in `chosen`: written to `events` by
    /// its row's place first. The viewed item, an item that can't be bought and one the picker lacks change nothing.
    static func toggle(
        _ id: ProductSummary.ID,
        isOn: Bool,
        in items: [ProductSummary],
        chosen: Binding<Set<ProductSummary.ID>>,
        events: BundlePickerEvents
    ) {
        guard let index = items.firstIndex(where: { $0.id == id }), canChoose(at: index, in: items) else { return }
        events.toggled(index: index, isOn: isOn)
        if isOn {
            chosen.wrappedValue.insert(id)
        } else {
            chosen.wrappedValue.remove(id)
        }
    }

    /// Whether Add starts, as the app adds nothing yet: written to `events` with the `count` of items it adds.
    static func add(work: inout BundlePickerWork, count: Int, events: BundlePickerEvents) -> Bool {
        guard work.start() else { return false }
        events.addTapped(count: count)
        return true
    }

    /// What VoiceOver hears of the picker: a group named by the app's `title`, whose rows and button keep their own
    /// words.
    static func accessibility(title: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(title)))
    }

    /// What VoiceOver hears of the strip of photos: nothing, since each photo and its plus mark only repeat the rows.
    static let stripAccessibility = ViewAccessibility.hidden

    /// What VoiceOver hears of Add: a button named by the app's `title`, such as "Add 2 to cart", whose value is "In
    /// progress" while the app adds (`isAdding`). Activating it adds, as a tap does.
    static func addAccessibility(title: Text, isAdding: Bool) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(title)),
            value: isAdding ? InProgressAnnouncement.value : nil,
            activation: ViewAccessibility.ActionValue(BundlePickerAction.add)
        )
    }
}

/// What activating a bundle picker's button asks for, through VoiceOver, Voice Control or Full Keyboard Access.
enum BundlePickerAction: Hashable, Sendable {
    /// Add the bundle.
    case add
}

/// Whether the app is adding a bundle: one add at a time, each a new start, so adding again runs the app again.
struct BundlePickerWork: Hashable {
    /// Which start the app is working on, counted from 1; nil while it adds nothing. The picker awaits it in a task of
    /// its own, which a new start starts, so leaving the picker cancels the wait.
    private(set) var pending: Int?
    /// How many adds have started.
    private var starts = 0

    /// Whether the app is adding.
    var isAdding: Bool {
        pending != nil
    }

    /// Starts an add where none runs, and whether it did.
    mutating func start() -> Bool {
        guard pending == nil else { return false }
        starts += 1
        pending = starts
        return true
    }

    /// The add ended, gone through or cancelled.
    mutating func end() {
        pending = nil
    }
}

/// What a bundle picker writes to the log, under "ui.bundle-picker": a row put in the bundle or taken out, by its
/// place, and Add, with how many items it adds. Never an item's identifier, name or price, nor the total.
struct BundlePickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.bundle-picker"

    /// Events written to `log`, under the picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person put the row at `index`, the viewed item at 0, in the bundle (`isOn`) or took it out.
    func toggled(index: Int, isOn: Bool) {
        log.info("toggled index=\(index) isOn=\(isOn)")
    }

    /// A person tapped Add, which adds `count` items.
    func addTapped(count: Int) {
        log.info("addTapped count=\(count)")
    }
}

/// A bundle picker's lengths where it's drawn: its tokens over the theme's.
struct BundlePickerMetrics: Hashable {
    /// The side of each square photo in the strip.
    let imageSide: CGFloat
    /// The space between a photo and the plus mark beside it, and between the strip's lines.
    let spacing: CGFloat

    /// The metrics of a picker with `tokens` in `theme`.
    init(_ tokens: BundlePickerTokens, in theme: ResolvedTheme) {
        imageSide = TokenSafety.spacing(tokens.imageSide, in: theme, standard: theme.sizes.ringDiameter(.large))
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
    }
}
