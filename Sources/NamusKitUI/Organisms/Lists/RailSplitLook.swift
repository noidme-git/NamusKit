import NamusKitCore
import SwiftUI

/// How wide a rail beside its pane is, what VoiceOver hears of its entries, and what a choice and Try Again do.
enum RailSplitLook {
    /// The share of the split's width the rail takes, before the theme's narrowest grid column caps it: a quarter,
    /// so a phone held upright keeps most of its width for the pane.
    static let railShare: CGFloat = 0.25

    /// How many rows of placeholders stand for a pane while it loads, under the line for its heading.
    static let placeholderRows = 4

    /// The rail's width in a split `width` points wide: ``railShare`` of it, at most the narrowest column of
    /// `layout`'s grid at that width and `sizeClass`; half a compact column before the split has a width.
    static func railWidth(in width: CGFloat, layout: Theme.Layout, sizeClass: UserInterfaceSizeClass?) -> CGFloat {
        guard width.isFinite, width > 0 else {
            return max(TokenSafety.length(layout.compact.minimumColumnWidth) / 2, 1)
        }
        let metrics = layout[layout.widthClass(forWidth: width, sizeClass: sizeClass)]
        return min(width * railShare, max(TokenSafety.length(metrics.minimumColumnWidth), 1))
    }

    /// What VoiceOver hears of the entry at `index` of `count`: the app's words, as the button reads them, then its
    /// place, "3 of 12", selected while `isChosen`.
    static func entryAccessibility(index: Int, count: Int, isChosen: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: .given(KitWords.part(Text(index + 1, format: .number), of: Text(count, format: .number))),
            traits: isChosen ? .isSelected : []
        )
    }

    /// The rail, or the chips in its place: read before the pane.
    static let railAccessibility = ViewAccessibility(sortPriority: 1)

    /// The pane: a container whose parts read as the app made them, where VoiceOver moves after a choice.
    static let paneAccessibility = ViewAccessibility(element: .container)

    /// A person chose the item `id`, at `index`: written to `events` before the app's `selection` takes it; the one
    /// already chosen writes nothing and changes nothing.
    static func choose<ID: Hashable>(_ id: ID, at index: Int, selection: Binding<ID>, events: RailSplitEvents) {
        guard selection.wrappedValue != id else { return }
        events.chosen(index: index)
        selection.wrappedValue = id
    }

    /// Whether the chip for the item `id`, at `index`, is on: while it's the one chosen. Turned on, it's chosen, as
    /// ``choose(_:at:selection:events:)`` chooses, then `onChoose` runs; turned off, nothing changes, as one is always
    /// chosen.
    @MainActor
    static func chipIsOn<ID: Hashable>(
        _ id: ID,
        at index: Int,
        selection: Binding<ID>,
        events: RailSplitEvents,
        onChoose: @escaping @MainActor () -> Void = {}
    ) -> Binding<Bool> {
        Binding { @MainActor in
            selection.wrappedValue == id
        } set: { @MainActor isOn in
            guard isOn else { return }
            choose(id, at: index, selection: selection, events: events)
            onChoose()
        }
    }

    /// What Try Again does: writes it to `events`, then runs the app's `onRetry`.
    static func retry(events: RailSplitEvents, onRetry: () -> Void) {
        events.retryTapped()
        onRetry()
    }
}

/// A rail at the leading edge, as wide as ``RailSplitLook/railWidth(in:layout:sizeClass:)`` makes it for the width
/// given, and the pane after it, `spacing` apart, both as tall as the split: laid out in one pass, and mirrored in
/// right-to-left languages, as every layout is.
struct RailSplitLayout: Layout {
    let spacing: CGFloat
    let layout: Theme.Layout
    let sizeClass: UserInterfaceSizeClass?

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let rail = RailSplitLook.railWidth(in: proposal.width ?? 0, layout: layout, sizeClass: sizeClass)
        let paneWidth = proposal.width.map { max($0 - rail - spacing, 0) }
        let railSize = subviews[0].sizeThatFits(ProposedViewSize(width: rail, height: proposal.height))
        let paneSize = subviews[1].sizeThatFits(ProposedViewSize(width: paneWidth, height: proposal.height))
        return CGSize(
            width: proposal.width ?? rail + spacing + paneSize.width,
            height: proposal.height ?? max(railSize.height, paneSize.height)
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count == 2 else { return }
        let rail = RailSplitLook.railWidth(in: bounds.width, layout: layout, sizeClass: sizeClass)
        subviews[0].place(
            at: bounds.origin,
            anchor: .topLeading,
            proposal: ProposedViewSize(width: rail, height: bounds.height)
        )
        subviews[1].place(
            at: CGPoint(x: bounds.minX + rail + spacing, y: bounds.minY),
            anchor: .topLeading,
            proposal: ProposedViewSize(width: max(bounds.width - rail - spacing, 0), height: bounds.height)
        )
    }
}

/// What a rail beside its pane writes to the log, under "ui.rail-split": a person's choice and Try Again, and a
/// failed pane shown, each with a place. Never an item's words or identifier.
struct RailSplitEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.rail-split"

    /// Events written to `log`, under the split's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the item at `index` in the rail, or its chip.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// The pane of the item chosen at `index` showed that it failed to load.
    func paneFailed(index: Int) {
        log.warning("paneFailed index=\(index)")
    }

    /// A person tapped Try Again in a failed pane.
    func retryTapped() {
        log.info("retryTapped")
    }
}
