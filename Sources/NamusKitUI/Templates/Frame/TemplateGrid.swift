import SwiftUI

extension EnvironmentValues {
    /// How the template whose pane a view is in lays itself out, so a grid in the pane takes the template's columns;
    /// nil outside a template's pane.
    @Entry var paneArrangement: TemplateArrangement?
}

/// Cards in a tabbed screen's pane, laid out as a ``GridTemplate`` lays its cards: in the template's columns, each as
/// wide as the others, a gutter apart, so as many as fit side by side, and one column at accessibility text sizes.
/// Outside a template's pane there are no template columns to take, so the cards stack in one column.
///
/// Internal: the kit's pages draw their cards in a ``TabbedTemplate``'s panes with it, so a store's items take the
/// columns a grid of products takes; the one rule for the columns is ``GridTemplateLook/columns(_:)``.
package struct TemplateGrid<Content: View>: View {
    /// The cards, in order.
    @ViewBuilder let content: Content

    /// The grid of `content`'s cards.
    package init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    @Environment(\.paneArrangement) private var arrangement
    @Environment(\.resolvedTheme) private var theme

    package var body: some View {
        LazyVGrid(
            columns: TemplateGridLook.columns(arrangement),
            alignment: .leading,
            spacing: arrangement?.gutter ?? theme.spacing.medium
        ) {
            content
        }
    }
}

/// A pane's grid's rule: the template's columns where it's in one, one column where it isn't.
enum TemplateGridLook {
    /// The columns of a grid in a pane laid out by `arrangement`: the grid template's own; one where there's none.
    static func columns(_ arrangement: TemplateArrangement?) -> [GridItem] {
        arrangement.map(GridTemplateLook.columns) ?? [GridItem(.flexible(), alignment: .top)]
    }
}
