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
/// of the split's width, at most the theme's narrowest grid column, and scrolls on its own; so does the pane, which
/// starts at its top for each choice. Where the chosen one's pane is still loading, placeholders stand in its place;
/// where it's empty, the app's `empty` line; where it failed, the app's `failure` line, with Try Again where the app
/// gives `onRetry`. Offline, the pane keeps what the app last had.
///
/// - States: chosen; the pane loading, loaded, empty or failed.
/// - Interactions: choose in the rail; scroll either side; Try Again.
///
/// VoiceOver reads the rail first, each entry as a button by the app's words, with its place, "3 of 12", and the
/// chosen one as selected; choosing moves VoiceOver into the pane. While the pane loads, its placeholders read as one
/// "Loading" element. At accessibility text sizes the rail gives way to a row of chips over the pane, which scrolls
/// sideways, the chosen chip on. The rail sits at the leading edge, so on the right in right-to-left languages. Its
/// spacing, surfaces and text come from the theme.
///
/// It writes to the log under "ui.rail-split": at info, a person's choice, with its place, and Try Again; at warning,
/// a failed pane shown, with the chosen one's place. Never an item's words or identifier. Each chip writes its own
/// taps.
///
/// Don't put a scroll view or a `List` in the pane: the pane scrolls itself. Don't use it for a few choices that
/// filter one list: that's a ``ChipGroup``.
///
/// - Made of: buttons in the ``CardSurfaceButtonStyle`` in a rail that scrolls; toggles in the ``ChipToggleStyle``
///   at accessibility sizes; placeholders of ``SkeletonBlock``s under `skeleton(_:)`; the app's line with a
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
    @AccessibilityFocusState private var isPaneFocused: Bool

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
                let split = RailSplitLayout(spacing: theme.spacing.small, layout: theme.layout, sizeClass: sizeClass)
                split {
                    rail(events: events)
                    paneColumn(chosenIndex, events: events)
                }
            }
        }
        .onChange(of: phase == .failed ? chosenIndex : nil, initial: true) { _, failedIndex in
            if let failedIndex {
                events.paneFailed(index: failedIndex)
            }
        }
    }

    /// The entries in a column that scrolls, read before the pane.
    private func rail(events: RailSplitEvents) -> some View {
        ScrollView {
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
                    )
                }
            }
            .padding(.vertical, theme.spacing.xSmall)
        }
        .scrollIndicators(.hidden)
        .viewAccessibility(RailSplitLook.railAccessibility)
    }

    /// The entries as chips in a row that scrolls sideways, the chosen one on: the rail at accessibility text sizes.
    private func chips(events: RailSplitEvents) -> some View {
        ScrollView(.horizontal) {
            HStack(spacing: theme.spacing.xSmall) {
                ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                    let isOn = RailSplitLook.chipIsOn(item.id, at: index, selection: selection, events: events) {
                        isPaneFocused = true
                    }
                    Toggle(isOn: isOn) {
                        entry(item)
                    }
                    .toggleStyle(.chip)
                    .viewAccessibility(
                        RailSplitLook.entryAccessibility(index: index, count: items.count, isChosen: isOn.wrappedValue)
                    )
                }
            }
            .padding(.vertical, theme.spacing.xxSmall)
        }
        .scrollIndicators(.hidden)
        .viewAccessibility(RailSplitLook.railAccessibility)
    }

    /// The chosen item's pane, as its phase stands, in a column that scrolls from its top for each choice.
    private func paneColumn(_ chosenIndex: Int?, events: RailSplitEvents) -> some View {
        ScrollView {
            Group {
                switch phase {
                case .loading:
                    RailSplitPlaceholders()
                case .loaded, .offline:
                    if let chosenIndex {
                        pane(items[chosenIndex])
                    }
                case .empty:
                    if let empty {
                        ContentLine(empty)
                    }
                case .failed:
                    if let failure {
                        ContentLine(failure, onRetry: onRetry.map { onRetry in
                            { RailSplitLook.retry(events: events, onRetry: onRetry) }
                        })
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .viewAccessibility(RailSplitLook.paneAccessibility)
            .accessibilityFocused($isPaneFocused)
        }
        .id(selection.wrappedValue)
    }

    /// Chooses the item `id`, at `index`, as a person's tap does, and moves VoiceOver into its pane.
    private func choose(_ id: Item.ID, at index: Int, events: RailSplitEvents) {
        RailSplitLook.choose(id, at: index, selection: selection, events: events)
        isPaneFocused = true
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

/// What stands for a pane while it loads: a heading's line and rows of a picture beside two lines, read as one
/// "Loading" element.
private struct RailSplitPlaceholders: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            SkeletonBlock(width: 120)
            ForEach(0..<RailSplitLook.placeholderRows, id: \.self) { _ in
                HStack(spacing: theme.spacing.small) {
                    SkeletonBlock(.roundedRectangle, width: 48, height: 48)
                    VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                        SkeletonBlock()
                        SkeletonBlock(width: 80)
                    }
                }
            }
        }
        .padding(.vertical, theme.spacing.xSmall)
        .skeleton(true)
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
