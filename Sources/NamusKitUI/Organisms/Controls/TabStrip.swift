import NamusKitCore
import SwiftUI

/// A row of tabs that always keeps one chosen, such as a feed's categories, a shop's sections or its deals by kind:
/// choosing a tab moves the choice to it, and the chosen tab can't be cleared, as a ``ChipGroup``'s choice can.
///
/// The tabs are the theme's chips by default, the chosen one selected, with its checkmark, so the choice shows by more
/// than colour; it changes at once, as a chip group's does. ``Style/underline`` draws the tabs as their titles, the
/// chosen one heavier over a line in the accent, which slides to the next tab as the choice moves, in the theme's
/// motion, and fades there with Reduce Motion; each title keeps the room of its heavier look, so no other tab moves. A
/// tab can show the app's count after its title, such as what's new in a category. The row scrolls sideways when the
/// tabs don't fit, on one line at every text size, and keeps the chosen tab in view; it lays out from the leading edge,
/// so it mirrors in right-to-left languages. Each choice plays the theme's selection haptic.
///
/// ```swift
/// TabStrip(selection: $category, tabs: categories) { Text($0.name) }
/// TabStrip(selection: $section, tabs: sections, style: .underline, counts: newItems) { Text($0.title) }
/// ```
///
/// VoiceOver reads each tab as a button named by its title, selected while it's chosen, then its count and its place,
/// such as "12, 2 of 6"; Voice Control answers to each title, and each tab takes the keyboard's focus ring.
///
/// It writes to the log under "ui.tab-strip": at info the place of each tab a person chooses. Never a tab's title.
///
/// Don't use it for a choice that can be cleared or for several at once: that's a ``ChipGroup``. Don't use it for an
/// app's main sections: those are the system's tab bar.
///
/// - Made of: a chip for each tab, as a ``Chip`` draws it, or its title in the text roles over a line in the accent,
///   with a ``CountText`` after the title where it has a count, each a button, in a horizontal scroll view.
/// - Used by: ``TabbedTemplate``'s tabs, ``RailSplit``'s chips at accessibility text sizes, and an app's feed
///   categories, shop sections and deals by kind.
public struct TabStrip<Item: Hashable>: View {
    /// How a tab strip draws its tabs.
    public enum Style: Sendable, Hashable, CaseIterable {
        /// The theme's chips, the chosen one selected: the default.
        case chips
        /// The tabs' titles, the chosen one heavier, over a line that slides to it.
        case underline
    }

    private let selection: Binding<Item>
    private let tabs: [Item]
    private let style: Style
    private let counts: [Item: Int]
    private let title: (Item) -> Text

    /// Creates a row of tabs.
    ///
    /// - Parameters:
    ///   - selection: The chosen tab, one of `tabs`.
    ///   - tabs: The tabs, in order, each once.
    ///   - style: How the tabs are drawn: the theme's chips by default.
    ///   - counts: The tabs' counts, each shown after its tab's title, such as what's new in it; none by default.
    ///   - title: A tab's title.
    public init(
        selection: Binding<Item>,
        tabs: [Item],
        style: Style = .chips,
        counts: [Item: Int] = [:],
        title: @escaping (Item) -> Text
    ) {
        self.selection = selection
        self.tabs = tabs
        self.style = style
        self.counts = counts
        self.title = title
    }

    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        TabStripRow(
            selection: selection,
            tabs: tabs,
            style: style,
            counts: counts,
            writeChoice: TabStripEvents(log: log).chosen,
            spokenTitle: title,
            title: title
        )
    }
}

/// A tab strip's row: the one owner of how a row of tabs that always keeps one chosen is drawn, read and chosen, for a
/// ``TabStrip``, whose titles are the app's words, and for a ``RailSplit``'s chips at accessibility text sizes, whose
/// titles are the app's own views, such as a `Label`. Each writes a choice as its own, under its own category.
struct TabStripRow<Item: Hashable, Title: View>: View {
    private let selection: Binding<Item>
    private let tabs: [Item]
    private let style: TabStrip<Item>.Style
    private let counts: [Item: Int]
    private let writeChoice: (_ index: Int) -> Void
    private let spokenTitle: ((Item) -> Text)?
    private let title: (Item) -> Title

    /// A row of `tabs` choosing into `selection`, drawn in `style`, each tab's count from `counts` after its `title`,
    /// each choice a person makes written by its place through `writeChoice`, the owner's own log entry. A tab is
    /// named for VoiceOver and Voice Control by its `spokenTitle`; with none, by the words its title view shows, as a
    /// button's label names it.
    init(
        selection: Binding<Item>,
        tabs: [Item],
        style: TabStrip<Item>.Style = .chips,
        counts: [Item: Int] = [:],
        writeChoice: @escaping (_ index: Int) -> Void,
        spokenTitle: ((Item) -> Text)?,
        @ViewBuilder title: @escaping (Item) -> Title
    ) {
        self.selection = selection
        self.tabs = tabs
        self.style = style
        self.counts = counts
        self.writeChoice = writeChoice
        self.spokenTitle = spokenTitle
        self.title = title
    }

    @Environment(\.resolvedTheme) private var theme
    @Namespace private var line
    @State private var choices = 0

    var body: some View {
        let chosen = selection.wrappedValue
        let isUnderlined = style == .underline
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                HStack(spacing: TabStripLook.spacing(isUnderlined: isUnderlined, in: theme)) {
                    ForEach(Array(tabs.enumerated()), id: \.element) { index, item in
                        TabStripTab(
                            title: title(item),
                            spokenTitle: spokenTitle?(item),
                            count: counts[item],
                            index: index,
                            total: tabs.count,
                            isChosen: item == chosen,
                            isUnderlined: isUnderlined,
                            line: line
                        ) {
                            choose(index)
                        }
                        .id(item)
                    }
                }
                .padding(.vertical, theme.spacing.xxSmall)
                // Only the line moves: chips change at once, as a chip group's do.
                .motion(.standard, value: isUnderlined ? chosen : nil)
            }
            .scrollIndicators(.hidden)
            .onAppear {
                proxy.scrollAtOnce(to: chosen)
            }
            .onChange(of: chosen) { _, chosen in
                proxy.scrollAtOnce(to: chosen)
            }
        }
        .viewAccessibility(TabStripLook.accessibility)
        .haptic(.selection, trigger: choices)
    }

    /// Chooses the tab at `index`, as a tap or VoiceOver asks.
    private func choose(_ index: Int) {
        if TabStripLook.choose(index, in: tabs, selection: selection, writeChoice: writeChoice) {
            choices += 1
        }
    }
}

/// One tab of the strip as a button: a chip, selected while it's chosen, or its title over the line that marks the
/// chosen one, with its count after the title; read by its spoken title, or its title view's words, then its count
/// and its place among the `total`.
private struct TabStripTab<Title: View>: View {
    let title: Title
    /// The tab's name for VoiceOver and Voice Control; nil where the title view's words name it.
    let spokenTitle: Text?
    let count: Int?
    let index: Int
    let total: Int
    let isChosen: Bool
    let isUnderlined: Bool
    /// The namespace the chosen tab's line slides in.
    let line: Namespace.ID
    let choose: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button(action: choose) {
            if isUnderlined {
                TabStripUnderlinedTitle(title: title, count: count, isChosen: isChosen, line: line)
            } else {
                ChipButtonLabel(title: TabStripChipTitle(title: title, count: count), isSelected: isChosen)
            }
        }
        .buttonStyle(MarkButtonStyle(
            focusShape: isUnderlined ? theme.corners.smallControl : ChipToggle.focusShape(in: theme)
        ))
        .viewAccessibility(TabStripLook.tabAccessibility(
            title: spokenTitle,
            count: count,
            index: index,
            of: total,
            isChosen: isChosen
        )) { (_: TabStripLook.Action) in
            choose()
        }
    }
}

/// A tab's words on its chip: its title, then its count where it has one, quieter than the title, as a chip group's
/// options show theirs.
private struct TabStripChipTitle<Title: View>: View {
    let title: Title
    let count: Int?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChipMetrics(theme.components.chip, in: theme).spacing) {
            title
            if let count {
                CountText(count)
                    .textLook(ChipGroupLook.countLook(in: theme))
            }
        }
    }
}

/// A tab's title for the underline style: heavier while it's chosen, with its count after it, over the line that
/// marks the chosen tab, as wide as the title; the line slides between tabs where the theme's motion moves and fades
/// where it's reduced. Every tab keeps the line's room, and the room of its title's heavier, chosen look, so choosing
/// one moves nothing else.
private struct TabStripUnderlinedTitle<Title: View>: View {
    let title: Title
    let count: Int?
    let isChosen: Bool
    let line: Namespace.ID

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    var body: some View {
        let thickness = theme.borders.emphasized.points(displayScale: displayScale)
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
            ZStack {
                // The chosen look, drawn hidden under the title, holds its heavier width whether or not it's chosen.
                title
                    .textLook(TabStripLook.titleLook(isChosen: true))
                    .hidden()
                title
                    .textLook(TabStripLook.titleLook(isChosen: isChosen))
            }
            if let count {
                CountText(count)
                    .textLook(TextRole.secondary.look)
            }
        }
        .padding(.horizontal, theme.spacing.xSmall)
        .padding(.top, theme.spacing.xSmall)
        .padding(.bottom, theme.spacing.xSmall + thickness)
        .overlay(alignment: .bottom) {
            if isChosen {
                Capsule()
                    .fill(theme.palette.accent.text)
                    .frame(height: thickness)
                    .modifier(TabStripSlide(line: line, slides: TabStripLook.slides(theme.motion)))
            }
        }
    }
}

/// Moves the chosen tab's line from the tab chosen before, where it `slides`; otherwise the line under the tab chosen
/// before fades out as the chosen tab's fades in.
private struct TabStripSlide: ViewModifier {
    let line: Namespace.ID
    let slides: Bool

    func body(content: Content) -> some View {
        if slides {
            content.matchedGeometryEffect(id: TabStripLook.lineID, in: line)
        } else {
            content
        }
    }
}

#Preview("Tab strip") {
    @Previewable @State var chips = "All"
    @Previewable @State var underline = "Fruit"
    let tabs = ["All", "Fruit", "Vegetables", "Dairy", "Bakery", "Snacks"]
    ThemesPreview {
        TabStrip(selection: $chips, tabs: tabs) { Text(verbatim: $0) }
            .frame(width: 320)
        TabStrip(selection: $underline, tabs: tabs, style: .underline, counts: ["Fruit": 12]) {
            Text(verbatim: $0)
        }
        .frame(width: 320)
    }
}
