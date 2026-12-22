import SwiftUI

/// Where each of a screen's panes was scrolled, so a pane people come back to opens where they left it: pure value
/// code, which the panes and their tests read alike.
struct TemplatePaneOffsets<Item: Hashable> {
    /// How far the pane showing now is scrolled from its top, in points.
    var current: CGFloat = 0
    /// Where each pane people left was scrolled.
    private var saved: [Item: CGFloat] = [:]

    /// Leaves the pane `old` where it is now and opens `new`: the offset to scroll `new` to, where people left it, or
    /// its top for a pane never opened.
    mutating func switching(from old: Item, to new: Item) -> CGFloat {
        saved[old] = current
        current = saved[new] ?? 0
        return current
    }
}

/// A screen's panes, one per tab: the chosen one in one scroll view at the arrangement's margins, under `lead` where
/// the screen gives one, such as its header at accessibility text sizes. A ``TemplateGrid`` in a pane takes the
/// arrangement's columns. Each pane opens where people left it, and as
/// the chosen tab changes VoiceOver moves to the new pane, a group read by its tab's title. One scroll view, whichever
/// pane shows, so the screen's chrome follows its scroll.
struct TemplatePanes<Item: Hashable, Lead: View, Pane: View>: View {
    let arrangement: TemplateArrangement
    let chosen: Item
    let title: (Item) -> Text
    let lead: Lead
    let pane: (Item) -> Pane

    @State private var position = ScrollPosition(edge: .top)
    /// Where each pane was scrolled, kept where the scroll's every step doesn't draw the panes anew.
    @State private var offsets = ScrollReadingBox(TemplatePaneOffsets<Item>())
    @AccessibilityFocusState private var focusedPane: Item?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: theme.spacing.large) {
                lead
                pane(chosen)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // A grid in the pane takes the template's columns, as a grid template's cards do.
                    .environment(\.paneArrangement, arrangement)
                    .viewAccessibility(TabbedTemplateLook.pane(titled: title(chosen)))
                    .accessibilityFocused($focusedPane, equals: chosen)
                    // A pane of its own for each tab, so one tab's rows never stand in for another's.
                    .id(chosen)
            }
            .padding(.vertical, theme.spacing.large)
        }
        .contentMargins(.horizontal, arrangement.margin, for: .scrollContent)
        .scrollPosition($position)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            TemplateScroll(geometry).offset
        } action: { _, offset in
            offsets.value.current = offset
        }
        .onChange(of: chosen) { old, new in
            position.scrollTo(y: offsets.value.switching(from: old, to: new))
            focusedPane = new
        }
    }
}
