import NamusKitCore
import SwiftUI

/// How wide a rail beside its pane is, what VoiceOver hears of its entries, what a choice and Try Again do, and where
/// VoiceOver's focus goes in a pane a person chose.
enum RailSplitLook {
    /// How many rows of placeholders stand for a pane while it loads, under the line for its heading.
    static let placeholderRows = 4

    /// The side of the picture in each placeholder row at `density`, while text is drawn at `textScale` times its
    /// default size: a list row's leading picture, a medium ``Avatar``'s, which follows the theme's density and grows
    /// with the text within its limit.
    static func placeholderSide(density: Theme.Density, textScale: CGFloat) -> CGFloat {
        Avatar.Size.medium.diameter(density: density, textScale: textScale)
    }

    /// The rail's width in a split `width` points wide: the share `tokens` give of it, a quarter unless they say
    /// otherwise, at most the narrowest column of `layout`'s grid at that width and `sizeClass`; half a compact column
    /// before the split has a width.
    static func railWidth(
        in width: CGFloat,
        layout: Theme.Layout,
        sizeClass: UserInterfaceSizeClass?,
        tokens: RailSplitTokens
    ) -> CGFloat {
        guard width.isFinite, width > 0 else {
            return max(TokenSafety.length(layout.compact.minimumColumnWidth) / 2, 1)
        }
        let metrics = layout[layout.widthClass(forWidth: width, sizeClass: sizeClass)]
        let share = TokenSafety.share(tokens.railShare ?? RailSplitTokens.standardRailShare)
        return min(width * share, max(TokenSafety.length(metrics.minimumColumnWidth), 1))
    }

    /// What VoiceOver hears of the entry at `index` of `count`: the app's words, as the button reads them, then its
    /// place, "3 of 12", selected while `isChosen`. Activating it, as VoiceOver, Voice Control and Full Keyboard Access
    /// do, runs ``EntryAction/choose``, the entry's own tap, so it's written alike.
    static func entryAccessibility(index: Int, count: Int, isChosen: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: .given(KitWords.part(Text(index + 1, format: .number), of: Text(count, format: .number))),
            traits: isChosen ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(EntryAction.choose)
        )
    }

    /// What activating an entry asks for.
    enum EntryAction: Hashable, Sendable {
        /// Choose it, as a tap does.
        case choose
    }

    /// The rail, or the chips in its place: read before the pane.
    static let railAccessibility = ViewAccessibility(sortPriority: 1)

    /// The pane: a container whose parts read as the app made them.
    static let paneAccessibility = ViewAccessibility(element: .container)

    /// A person chose the item `id` in the rail, at `index`: written to `events` before the app's `selection` takes
    /// it. Returns the theme's haptic that marks the choice, selection; the one already chosen writes nothing, changes
    /// nothing and returns none.
    @discardableResult
    static func choose<ID: Hashable>(
        _ id: ID,
        at index: Int,
        selection: Binding<ID>,
        events: RailSplitEvents
    ) -> Theme.HapticEvent? {
        guard selection.wrappedValue != id else { return nil }
        events.chosen(index: index)
        selection.wrappedValue = id
        return .selection
    }

    /// The part of a pane the kit draws, which VoiceOver's focus can move to.
    enum PaneFocus: Hashable, Sendable {
        /// The placeholders, read as one "Loading" element.
        case loading
        /// The app's line where the pane is empty or failed.
        case line
    }

    /// Where VoiceOver's focus goes in the pane a person chose, as it stands in `phase`: to its "Loading" element, or
    /// to the app's empty or failed line where the app gave one (`hasEmpty`, `hasFailure`). Nil for a loaded pane,
    /// whose parts are the app's, and for a phase that shows nothing: VoiceOver stays where it is.
    static func paneFocus(for phase: ContentPhase, hasEmpty: Bool, hasFailure: Bool) -> PaneFocus? {
        switch phase {
        case .loading: .loading
        case .empty: hasEmpty ? .line : nil
        case .failed: hasFailure ? .line : nil
        case .loaded, .offline: nil
        }
    }

    /// What Try Again does: writes it to `events`, then runs the app's `onRetry`.
    static func retry(events: RailSplitEvents, onRetry: () -> Void) {
        events.retryTapped()
        onRetry()
    }
}

/// A person's choice in a rail split, moving VoiceOver's focus into the pane it shows: the one owner of when the move
/// happens, so each step is one a test takes as the view does. Where it goes is
/// ``RailSplitLook/paneFocus(for:hasEmpty:hasFailure:)``.
///
/// The choice follows its pane from the moment it appears until its load ends: an app that starts the load from its
/// own task, after the choice, shows the pane in the phase it had before, so the move waits for the phase the app
/// sets. Once the load ends, loaded or not, later loads and refreshes of the same pane move nothing. A pane that shows
/// loaded and stays so keeps the request until its phase first changes, as nothing tells it from one whose app is
/// about to start its load.
///
/// Pure value code.
struct RailSplitPaneFocusRequest: Equatable {
    /// Whether the chosen pane has yet to appear.
    private var awaitsPane = false
    /// Whether the chosen pane's load has yet to end.
    private var awaitsLoad = false

    /// A person chose an entry: its pane takes the focus as it shows, and again as its load ends.
    mutating func chose() {
        awaitsPane = true
        awaitsLoad = true
    }

    /// The chosen pane appeared, in `phase`: where the focus goes, once for each choice.
    mutating func paneAppeared(in phase: ContentPhase, hasEmpty: Bool, hasFailure: Bool) -> RailSplitLook.PaneFocus? {
        guard awaitsPane else { return nil }
        awaitsPane = false
        return RailSplitLook.paneFocus(for: phase, hasEmpty: hasEmpty, hasFailure: hasFailure)
    }

    /// The chosen pane's phase changed to `phase`: where the focus goes, until a phase other than loading ends the
    /// choice's load.
    mutating func phaseChanged(to phase: ContentPhase, hasEmpty: Bool, hasFailure: Bool) -> RailSplitLook.PaneFocus? {
        guard awaitsLoad else { return nil }
        awaitsLoad = phase == .loading
        return RailSplitLook.paneFocus(for: phase, hasEmpty: hasEmpty, hasFailure: hasFailure)
    }
}

/// A rail at the leading edge, as wide as ``RailSplitLook/railWidth(in:layout:sizeClass:tokens:)`` makes it for the
/// width given, and the pane after it, `spacing` apart, both as tall as the split: laid out in one pass, and mirrored
/// in right-to-left languages, as every layout is.
struct RailSplitLayout: Layout {
    let spacing: CGFloat
    let layout: Theme.Layout
    let sizeClass: UserInterfaceSizeClass?
    let tokens: RailSplitTokens

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        guard subviews.count == 2 else { return .zero }
        let width = proposal.width ?? 0
        let rail = RailSplitLook.railWidth(in: width, layout: layout, sizeClass: sizeClass, tokens: tokens)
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
        let rail = RailSplitLook.railWidth(in: bounds.width, layout: layout, sizeClass: sizeClass, tokens: tokens)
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

    /// A person chose the item at `index` in the rail.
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
