import NamusKitCore
import SwiftUI

/// A rail of choices beside a pane that shows the chosen one: a shop's top categories beside what each holds, or a
/// sheet's filters beside the chosen filter's options.
///
/// ```swift
/// RailSplit(items: departments, selection: $departmentID, phase: aisle.phase) { department in
///     Label(department.name, systemImage: department.symbol)
/// } pane: { department in
///     DepartmentAisle(department)
/// }
/// ```
///
/// The app passes its items in the order they show, the one chosen, an entry for each, and the chosen one's pane; one
/// is always chosen, so a choice can be changed but not cleared. Each entry is a card the width of the rail, the
/// app's words centred under its symbol, and the chosen one takes the theme's selected look. The rail takes a quarter
/// of the split's width, or the share ``RailSplitTokens`` give, at most the theme's narrowest grid column, and scrolls
/// on its own, keeping the chosen entry in view as the split shows and as the choice changes, the person's or the
/// app's; the pane scrolls on its own too, from its top for each choice. Where the chosen one's pane is still loading,
/// placeholders stand in its place; where it's empty, the app's `empty` line; where it failed, the app's `failure`
/// line, with Try Again where the app gives `onRetry`. Offline, the pane keeps what the app last had. Each choice a
/// person makes plays the theme's selection haptic.
///
/// - States: chosen; the pane loading, loaded, empty or failed.
/// - Interactions: choose in the rail; scroll either side; Try Again.
///
/// VoiceOver reads the rail first, each entry as a button by the app's words, with its place, "3 of 12", and the
/// chosen one as selected. Once a person's choice shows its pane, VoiceOver moves to the pane's "Loading" element, or
/// to the app's empty or failed line; on a loaded pane, whose parts are the app's, it stays on the entry chosen. While
/// the pane loads, its placeholders read as one "Loading" element. At accessibility text sizes the rail gives way to a
/// row of chips over the pane, which scrolls sideways, each a button as the rail's entries are, the chosen chip
/// selected and kept in view. The rail sits at the leading edge, so on the right in right-to-left languages. Its
/// spacing, surfaces and text come from the theme, and its placeholders' pictures follow its density and the text
/// size.
///
/// It writes to the log under "ui.rail-split": at info, a person's choice, with its place, in the rail or the chips,
/// and Try Again; at warning, a failed pane shown, with the chosen one's place. Never an item's words or identifier.
///
/// Don't put a scroll view or a `List` in the pane: the pane scrolls itself. Don't use it for a few choices that
/// filter one list: that's a ``ChipGroup``.
///
/// - Made of: buttons in the ``CardSurfaceButtonStyle`` in a rail that scrolls; buttons drawn as ``Chip``s at
///   accessibility sizes; placeholders of ``SkeletonBlock``s under `skeleton(_:)`; the app's line with a
///   ``TextButtonStyle`` button.
/// - Used by: ``CategoryBrowserTemplate``, and an app's category browsers and filter sheets.
public struct RailSplit<Item: Identifiable, Entry: View, Pane: View>: View {
    private let items: [Item]
    private let selection: Binding<Item.ID>
    private let phase: ContentPhase
    private let empty: Text?
    private let failure: Text?
    private let onRetry: (() -> Void)?
    private let entry: (Item) -> Entry
    private let pane: (Item) -> Pane

    /// Creates a rail beside a pane.
    ///
    /// - Parameters:
    ///   - items: The choices, in the order they show in the rail.
    ///   - selection: The chosen one's identifier, which a choice in the rail changes.
    ///   - phase: Where the chosen one's pane stands: loaded by default.
    ///   - empty: The line shown in the pane when it's empty; nil, the default, shows nothing there.
    ///   - failure: The line shown in the pane when it failed to load; nil, the default, shows nothing there.
    ///   - onRetry: Loads the pane again; with it and `failure`, the failure line has Try Again.
    ///   - entry: An item's words in the rail, such as a `Label` with a symbol.
    ///   - pane: What the chosen item holds.
    public init(
        items: [Item],
        selection: Binding<Item.ID>,
        phase: ContentPhase = .loaded,
        empty: Text? = nil,
        failure: Text? = nil,
        onRetry: (() -> Void)? = nil,
        @ViewBuilder entry: @escaping (Item) -> Entry,
        @ViewBuilder pane: @escaping (Item) -> Pane
    ) {
        self.items = items
        self.selection = selection
        self.phase = phase
        self.empty = empty
        self.failure = failure
        self.onRetry = onRetry
        self.entry = entry
        self.pane = pane
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @EnvironmentLog private var log
    /// The choices a person made, each marked with the theme's selection haptic.
    @State private var choices = 0
    /// Whether the pane a person chose takes VoiceOver's focus once it appears, onto one of the kit's own parts.
    @State private var focusesChosenPane = false
    /// VoiceOver's focus on the pane's "Loading" element.
    @AccessibilityFocusState private var isLoadingFocused: Bool
    /// VoiceOver's focus on the app's empty or failed line.
    @AccessibilityFocusState private var isLineFocused: Bool

    /// The rail beside the pane, or the chips over it at accessibility text sizes.
    public var body: some View {
        let events = RailSplitEvents(log: log)
        let chosenIndex = items.firstIndex { $0.id == selection.wrappedValue }
        Group {
            if theme.stacksContent {
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    chips(events: events)
                    paneColumn(chosenIndex, events: events)
                }
            } else {
                let split = RailSplitLayout(
                    spacing: theme.spacing.small,
                    layout: theme.layout,
                    sizeClass: sizeClass,
                    tokens: theme.components.railSplit
                )
                split {
                    rail(events: events)
                    paneColumn(chosenIndex, events: events)
                }
            }
        }
        .haptic(.selection, trigger: choices)
        .onChange(of: phase == .failed ? chosenIndex : nil, initial: true) { _, failedIndex in
            if let failedIndex {
                events.paneFailed(index: failedIndex)
            }
        }
    }

    /// The entries in a column that scrolls, read before the pane.
    private func rail(events: RailSplitEvents) -> some View {
        RailSplitEntries(axis: .vertical, chosen: selection.wrappedValue) {
            VStack(spacing: theme.spacing.xSmall) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isChosen = item.id == selection.wrappedValue
                    Button {
                        choose(item.id, at: index, events: events)
                    } label: {
                        entry(item)
                            .labelStyle(RailSplitEntryLabelStyle())
                            .textRole(.tag)
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(theme.spacing.xSmall)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.cardSurface(isSelected: isChosen))
                    .viewAccessibility(
                        RailSplitLook.entryAccessibility(index: index, count: items.count, isChosen: isChosen)
                    ) { (_: RailSplitLook.EntryAction) in
                        choose(item.id, at: index, events: events)
                    }
                }
            }
            .padding(.vertical, theme.spacing.xSmall)
        }
        .viewAccessibility(RailSplitLook.railAccessibility)
    }

    /// The entries as chips in a row that scrolls sideways, the chosen one selected: the rail at accessibility text
    /// sizes, each a button as the rail's entries are.
    private func chips(events: RailSplitEvents) -> some View {
        RailSplitEntries(axis: .horizontal, chosen: selection.wrappedValue) {
            HStack(spacing: theme.spacing.xSmall) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isChosen = item.id == selection.wrappedValue
                    Button {
                        choose(item.id, at: index, events: events)
                    } label: {
                        ChipButtonLabel(title: entry(item), isSelected: isChosen)
                    }
                    .buttonStyle(MarkButtonStyle(focusShape: ChipToggle.focusShape(in: theme)))
                    .viewAccessibility(
                        RailSplitLook.entryAccessibility(index: index, count: items.count, isChosen: isChosen)
                    ) { (_: RailSplitLook.EntryAction) in
                        choose(item.id, at: index, events: events)
                    }
                }
            }
            .padding(.vertical, theme.spacing.xxSmall)
        }
        .viewAccessibility(RailSplitLook.railAccessibility)
    }

    /// The chosen item's pane, as its phase stands, in a column that scrolls from its top for each choice. Once the
    /// pane a person chose appears, VoiceOver's focus moves to the kit's own part of it, where there is one.
    private func paneColumn(_ chosenIndex: Int?, events: RailSplitEvents) -> some View {
        ScrollView {
            Group {
                switch phase {
                case .loading:
                    RailSplitPlaceholders()
                        .accessibilityFocused($isLoadingFocused)
                case .loaded, .offline:
                    if let chosenIndex {
                        pane(items[chosenIndex])
                    }
                case .empty:
                    if let empty {
                        ContentLine(empty, wordsFocus: $isLineFocused)
                    }
                case .failed:
                    if let failure {
                        ContentLine(failure, onRetry: onRetry.map { onRetry in
                            { RailSplitLook.retry(events: events, onRetry: onRetry) }
                        }, wordsFocus: $isLineFocused)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .viewAccessibility(RailSplitLook.paneAccessibility)
        }
        .onAppear {
            focusChosenPane()
        }
        .id(selection.wrappedValue)
    }

    /// Moves VoiceOver's focus to the kit's own part of the pane a person chose, once it has appeared, where there is
    /// one: its "Loading" element, or the app's empty or failed line. Once for each choice.
    private func focusChosenPane() {
        guard focusesChosenPane else { return }
        focusesChosenPane = false
        switch RailSplitLook.paneFocus(for: phase, hasEmpty: empty != nil, hasFailure: failure != nil) {
        case .loading: isLoadingFocused = true
        case .line: isLineFocused = true
        case nil: break
        }
    }

    /// Chooses the item `id`, at `index`, as a person's tap or activation does: marked with the theme's selection
    /// haptic, and its pane, once it appears, takes VoiceOver's focus.
    private func choose(_ id: Item.ID, at index: Int, events: RailSplitEvents) {
        guard RailSplitLook.choose(id, at: index, selection: selection, events: events) != nil else { return }
        choices += 1
        focusesChosenPane = true
    }
}

/// A rail split's entries in a scroll view along `axis` that keeps the `chosen` one in view: as it shows, and each time
/// the choice changes, scrolled the least way that shows it whole, at once, with no motion of its own, in either
/// direction.
private struct RailSplitEntries<ID: Hashable, Entries: View>: View {
    let axis: Axis.Set
    let chosen: ID
    @ViewBuilder let entries: Entries

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(axis) {
                entries
            }
            .scrollIndicators(.hidden)
            .onAppear {
                bringIntoView(chosen, with: reader)
            }
            .onChange(of: chosen) { _, chosen in
                bringIntoView(chosen, with: reader)
            }
        }
    }

    /// Scrolls to show the entry `id` whole, the least way, with no motion.
    private func bringIntoView(_ id: ID, with reader: ScrollViewProxy) {
        var transaction = Transaction()
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            reader.scrollTo(id)
        }
    }
}

/// An entry's `Label`, its symbol over its words, centred, to fit a narrow rail.
private struct RailSplitEntryLabelStyle: LabelStyle {
    @Environment(\.resolvedTheme) private var theme

    func makeBody(configuration: Configuration) -> some View {
        VStack(spacing: theme.spacing.xxSmall) {
            configuration.icon
            configuration.title
        }
    }
}

/// What stands for a pane while it loads, read as one "Loading" element: a heading's line half the pane's width, then
/// rows of a picture beside a full line and a half one, as a list's rows are. The picture is a list row's leading
/// picture, so it follows the theme's density and grows with the text, as the lines do.
struct RailSplitPlaceholders: View {
    @Environment(\.resolvedTheme) private var theme
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        let side = RailSplitLook.placeholderSide(density: theme.density, textScale: textScale)
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            RailSplitHalfLine()
            ForEach(0..<RailSplitLook.placeholderRows, id: \.self) { _ in
                HStack(spacing: theme.spacing.small) {
                    SkeletonBlock(.roundedRectangle, width: side, height: side)
                    VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                        SkeletonBlock()
                        RailSplitHalfLine()
                    }
                }
            }
        }
        .padding(.vertical, theme.spacing.xSmall)
        .skeleton(true)
    }
}

/// A placeholder's line half as wide as the room it's given, from the leading edge.
private struct RailSplitHalfLine: View {
    var body: some View {
        HStack(spacing: 0) {
            SkeletonBlock()
            Spacer(minLength: 0)
                .frame(maxWidth: .infinity)
        }
    }
}

#Preview("Rail split") {
    @Previewable @State var chosen = "Fruit"
    let aisles = ["Fruit", "Vegetables", "Dairy", "Bakery"].map(PreviewAisle.init)
    ThemesPreview {
        RailSplit(items: aisles, selection: $chosen) { aisle in
            Label(aisle.id, systemImage: "basket")
        } pane: { aisle in
            Text(verbatim: "Everything in \(aisle.id)")
        }
        .frame(width: 360, height: 320)
    }
}

/// An aisle the preview shows.
private struct PreviewAisle: Identifiable {
    let id: String
}
