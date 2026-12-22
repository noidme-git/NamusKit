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
/// chosen one as selected. A person's choice moves VoiceOver into its pane: to the pane's "Loading" element while it
/// loads, as it shows or as the app starts its load after the choice, then to the app's empty or failed line where
/// the load ends so; on a loaded pane, whose parts are the app's, it stays on the entry chosen. Once the choice's load
/// ends, later loads of the same pane move nothing. A pane that shows loaded as it's chosen, as one the app kept, has
/// had no load: nothing tells it from a pane whose app is about to start one, so its first load after the choice,
/// however much later, still moves VoiceOver to "Loading". While the pane loads, its placeholders read as one
/// "Loading" element. At accessibility text sizes the rail gives way to a ``TabStrip``'s chips over the pane, a row
/// that scrolls sideways, each chip a button read by the app's words and its place, the chosen one selected and kept
/// in view; a choice there moves VoiceOver to the pane as one in the rail does. The rail sits at the leading edge, so
/// on the right in right-to-left languages. Its spacing, surfaces and text come from the theme, and its placeholders'
/// pictures follow its density and the text size.
///
/// It writes to the log under "ui.rail-split": at info, a person's choice, in the rail or among the chips, with its
/// place, and Try Again; at warning, a failed pane shown, with the chosen one's place. Never an item's words or
/// identifier.
///
/// Don't put a scroll view or a `List` in the pane: the pane scrolls itself. Don't use it for a few choices that
/// filter one list: that's a ``ChipGroup``.
///
/// - Made of: buttons in the ``CardSurfaceButtonStyle`` in a rail that scrolls; a ``TabStrip``'s chips at
///   accessibility sizes; placeholders of ``SkeletonBlock``s under `skeleton(_:)`; the app's line with a
///   ``TextButtonStyle`` button.
/// - Used by: ``CategoryBrowserTemplate``,
///   ``FilterSheet``'s panes, and an app's category browsers and filter sheets.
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
    /// A person's choice, moving VoiceOver's focus onto the kit's own part of the pane it shows while it loads.
    @State private var paneFocus = RailSplitPaneFocusRequest()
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
        RailSplitEntries(chosen: selection.wrappedValue) {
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

    /// The entries as a tab strip's chips over the pane, read before it: the rail at accessibility text sizes. The
    /// strip plays its haptic for a person's choice and writes it as one in the rail is, to `events`; the pane they
    /// chose then takes VoiceOver's focus, as one chosen in the rail does.
    private func chips(events: RailSplitEvents) -> some View {
        let chosen = Binding {
            selection.wrappedValue
        } set: { @MainActor id in
            selection.wrappedValue = id
            paneFocus.chose()
        }
        return TabStripRow(
            selection: chosen,
            tabs: items.map(\.id),
            writeChoice: events.chosen,
            spokenTitle: nil
        ) { id in
            if let item = items.first(where: { $0.id == id }) {
                entry(item)
            }
        }
        .viewAccessibility(RailSplitLook.railAccessibility)
    }

    /// The chosen item's pane, as its phase stands, in a column that scrolls from its top for each choice. As the pane
    /// a person chose appears and as its phase changes, VoiceOver's focus moves to the kit's own part of it, where
    /// there is one and the choice's request says so.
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
            focus(paneFocus.paneAppeared(in: phase, hasEmpty: empty != nil, hasFailure: failure != nil))
        }
        .onChange(of: phase) { _, phase in
            focus(paneFocus.phaseChanged(to: phase, hasEmpty: empty != nil, hasFailure: failure != nil))
        }
        .id(selection.wrappedValue)
    }

    /// Moves VoiceOver's focus to `part`, the kit's own part of the pane a person chose: its "Loading" element, or the
    /// app's empty or failed line; nowhere for none.
    private func focus(_ part: RailSplitLook.PaneFocus?) {
        switch part {
        case .loading: isLoadingFocused = true
        case .line: isLineFocused = true
        case nil: break
        }
    }

    /// Chooses the item `id`, at `index`, as a person's tap or activation does: marked with the theme's selection
    /// haptic, and its pane takes VoiceOver's focus as it shows and loads.
    private func choose(_ id: Item.ID, at index: Int, events: RailSplitEvents) {
        guard RailSplitLook.choose(id, at: index, selection: selection, events: events) != nil else { return }
        choices += 1
        paneFocus.chose()
    }
}

/// A rail split's entries in a column that scrolls and keeps the `chosen` one in view: as it shows, and each time the
/// choice changes, scrolled the least way that shows it whole, at once, with no motion of its own, in either direction.
private struct RailSplitEntries<ID: Hashable, Entries: View>: View {
    let chosen: ID
    @ViewBuilder let entries: Entries

    var body: some View {
        ScrollViewReader { reader in
            ScrollView(.vertical) {
                entries
            }
            .scrollIndicators(.hidden)
            .onAppear {
                reader.scrollAtOnce(to: chosen)
            }
            .onChange(of: chosen) { _, chosen in
                reader.scrollAtOnce(to: chosen)
            }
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
