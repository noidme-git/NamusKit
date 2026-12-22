import SwiftUI

extension FilterBar where Sort == EmptyView {
    /// Creates a filter bar with a quick chip for each of `quickFacets`, without a sort menu.
    ///
    /// - Parameters:
    ///   - selection: What the results are filtered by.
    ///   - facets: Every facet the app offers, which name the tokens.
    ///   - quickFacets: The identifiers of the facets people reach for most, in the order their chips show; one the
    ///     bar's `facets` don't have is left out.
    ///   - onShowFilters: What the filters button does: show the app's filters.
    ///   - onShowFacet: What a quick chip does: show its facet alone, such as in a ``FilterSheet`` of that facet.
    public init(
        selection: Binding<FilterSelection>,
        facets: [FilterFacet],
        quickFacets: [FilterFacet.ID],
        onShowFilters: @escaping () -> Void,
        onShowFacet: @escaping (FilterFacet) -> Void
    ) {
        self.init(
            selection: selection,
            facets: facets,
            quickFacets: quickFacets,
            onShowFilters: onShowFilters,
            onShowFacet: onShowFacet
        ) {
            EmptyView()
        }
    }
}

/// A filter bar's quick chips: one for each facet the app names in `quickFacets`, before the tokens, titled by its
/// facet until something is chosen in it, then by the choice, selected; a tap shows that facet alone.
extension FilterBarLook {
    /// One quick facet, as its chip shows it.
    struct QuickChip: Identifiable, Equatable {
        /// The facet it opens.
        let facet: FilterFacet
        /// The words of its choice, which the chip shows in place of the facet's title; nil while nothing is chosen,
        /// and for a switch turned on, which keeps its title.
        let words: FacetChoiceWords?
        /// Whether something is chosen in its facet: the chip is drawn selected.
        let isChosen: Bool

        /// Its facet's identifier, which no other quick chip of the bar shares.
        var id: FilterFacet.ID {
            facet.id
        }
    }

    /// The symbol after a quick chip's words, saying it opens a choice.
    static let quickFacetSymbol = "chevron.down"

    /// The quick chips for `quickFacets` among `facets`, in the order the app names them, with what `selection`
    /// chooses in each: an identifier the bar's `facets` don't have is left out, and one named twice shows once.
    static func quickChips(
        _ selection: FilterSelection,
        facets: [FilterFacet],
        quickFacets: [FilterFacet.ID]
    ) -> [QuickChip] {
        var shown: Set<FilterFacet.ID> = []
        return quickFacets.compactMap { id in
            guard shown.insert(id).inserted, let facet = facets.first(where: { $0.id == id }) else { return nil }
            let choice = selection.choice(for: facet)
            return QuickChip(facet: facet, words: FacetChoiceWords(choice, in: facet), isChosen: choice != nil)
        }
    }

    /// What VoiceOver hears of a quick chip: its facet's title, which Voice Control answers to, then its choice,
    /// "Price, From 500 to 2,000", selected while something is chosen; a switch turned on says so by being selected.
    /// Activating it runs ``FilterBarQuickAction/open``, as a tap does.
    static func quickChipAccessibility(_ chip: QuickChip) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(chip.facet.title)),
            value: chip.words?.spoken,
            traits: chip.isChosen ? .isSelected : [],
            activation: ViewAccessibility.ActionValue(FilterBarQuickAction.open),
            inputLabels: [.given(chip.facet.title)]
        )
    }

    /// What a quick chip does: writes it, by the chip's position, then runs `onShowFacet` with its `facet`.
    static func showFacet(
        _ facet: FilterFacet,
        at index: Int,
        events: FilterBarEvents,
        onShowFacet: (FilterFacet) -> Void
    ) {
        events.quickFacetOpened(index: index)
        onShowFacet(facet)
    }
}

/// What a filter bar's quick chip runs, as a tap or VoiceOver's activation does.
enum FilterBarQuickAction: Hashable, Sendable {
    /// Show the chip's facet.
    case open
}

/// A filter bar's quick chip: its facet's title, or the choice made in it with how many more options, "Red +1", with a
/// chevron after, drawn selected while something is chosen; a button that shows the facet. It plays no haptic, as the
/// system's buttons don't, and its label takes taps over the minimum area.
struct FilterBarQuickChip: View {
    /// The facet and its choice.
    let chip: FilterBarLook.QuickChip
    /// What a tap, or VoiceOver's activation, does: writes it, then tells the app.
    let open: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button(action: open) {
            ChipButtonLabel(
                title: FilterBarQuickChipTitle(chip: chip),
                trailingSystemImage: FilterBarLook.quickFacetSymbol,
                isSelected: chip.isChosen
            )
        }
        .buttonStyle(MarkButtonStyle(focusShape: ChipToggle.focusShape(in: theme)))
        .viewAccessibility(FilterBarLook.quickChipAccessibility(chip)) { (_: FilterBarQuickAction) in
            open()
        }
    }
}

/// A quick chip's words: the choice, after its symbol where it has one, a rating's star, which VoiceOver skips, and
/// with "+1" after it for each option past the first, on the chip's baseline; the facet's title while nothing is
/// chosen, and for a switch. The star sits in the words, not the chip's leading place, which a chosen chip gives its
/// checkmark.
private struct FilterBarQuickChipTitle: View {
    let chip: FilterBarLook.QuickChip

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: ChipMetrics(theme.components.chip, in: theme).spacing) {
            if let symbol = chip.words?.symbol {
                Icon(systemImage: symbol, coloring: .inherited)
            }
            chip.words?.shown ?? chip.facet.title
            if let more = chip.words?.more, more > 0 {
                Text(KitWords.overflow(more))
            }
        }
    }
}

#Preview("Filter bar with quick facets") {
    @Previewable @State var selection: FilterSelection = {
        var selection = FilterSelection()
        selection.set(
            .range(500...2_000),
            for: FilterFacet(id: "price", title: Text(verbatim: "Price"), kind: .range(0...5_000, step: 100))
        )
        return selection
    }()
    let facets = [
        FilterFacet(id: "price", title: Text(verbatim: "Price"), kind: .range(0...5_000, step: 100)),
        FilterFacet(id: "rating", title: Text(verbatim: "Rating"), kind: .minimumRating()),
        FilterFacet(id: "cod", title: Text(verbatim: "Pay on delivery"), kind: .toggle)
    ]
    ThemesPreview {
        FilterBar(
            selection: $selection,
            facets: facets,
            quickFacets: ["price", "rating"],
            onShowFilters: {},
            onShowFacet: { _ in }
        )
        .frame(width: 360)
    }
}
