import SwiftUI

/// The facets of a sheet or a form, each a ``FacetSection`` in turn with whatever its owner adds under it, in a scroll
/// view, padded and spaced as the owner's tokens say.
///
/// Internal: ``FilterSheet`` and ``PreferenceForm`` share it, so a facet looks, reads and is chosen in one way in both.
struct FacetList<Accessory: View>: View {
    /// The facets, in the order they show.
    let facets: [FilterFacet]
    /// The choice the facets edit.
    @Binding var selection: FilterSelection
    /// The space around the facets.
    let padding: CGFloat
    /// The space between one facet and the next.
    let spacing: CGFloat
    /// What the owner shows under a facet, such as a form's Must match switch; nothing for a sheet of filters.
    @ViewBuilder let accessory: (FilterFacet) -> Accessory

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(facets) { facet in
                    VStack(alignment: .leading, spacing: theme.spacing.small) {
                        FacetSection(facet, selection: $selection)
                        accessory(facet)
                    }
                }
            }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension FacetList where Accessory == EmptyView {
    /// The facets alone, with nothing under them, as a sheet of filters shows them.
    init(facets: [FilterFacet], selection: Binding<FilterSelection>, padding: CGFloat, spacing: CGFloat) {
        self.init(facets: facets, selection: selection, padding: padding, spacing: spacing) { _ in EmptyView() }
    }
}
