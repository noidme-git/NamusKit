import NamusKitCore
import SwiftUI

/// The bar above results that shows what they're filtered by: a button that opens the app's filters, with how many
/// apply, a quick chip for each facet the app names, a token for each other filter that can be removed, "Clear all",
/// and the app's sort menu.
///
/// It reads the app's ``FilterSelection`` against its ``FilterFacet``s, in the order of the facets: each option chosen
/// is a ``FilterToken`` titled by the option, in the order of its facet's options; a range and a least rating are one
/// token titled by what's chosen, "500 – 2,000", money in its compact form, "₹1L – 3L", or "4 and up" after a star,
/// its remove button named by the facet; and a switch turned on, such as "Pay on delivery", is one token titled by the
/// facet. Removing a token clears its option or its facet; "Clear all" clears every one. The filters button carries a
/// ``Badge`` with how many facets apply, as an ``IconButton`` carries a count; a tap on the badge is the button's. The
/// tokens scroll sideways on one line from the leading edge, so they mirror in right-to-left languages, and the sort
/// menu stays at the trailing end; at the accessibility text sizes it goes under the tokens, so they keep the bar's
/// width.
///
/// The facets the app names in `quickFacets`, such as "Price" and "Pay on delivery", lead the tokens as chips, each
/// titled by its facet, with a chevron, until something is chosen in it: then by the choice, "Red +1", "₹1L – 3L" or
/// "★ 4 and up", selected, and its facet gets no token. A tap runs `onShowFacet` with the facet, for the app to show a
/// ``FilterSheet`` of that one facet.
///
/// ```swift
/// FilterBar(
///     selection: $filters,
///     facets: facets,
///     quickFacets: ["price", "delivery"],
///     onShowFilters: { isShowingFilters = true },
///     onShowFacet: { facet in quickFacet = facet }
/// ) {
///     SortMenu(options: orders, selection: $order)
/// }
/// ```
///
/// - States: no filters; filters applied, as tokens and a count; a quick facet open, or chosen in.
/// - Interactions: the filters button runs `onShowFilters`; a quick chip runs `onShowFacet`; a token's remove button
///   clears it; "Clear all" clears every filter.
///
/// VoiceOver reads the filters button, "Filters, 3 applied", then each quick chip, as a button, by its facet and then
/// its choice, "Price, From 500 to 2,000", selected while chosen, then each token: a range's or a rating's by its
/// facet and then its choice, each amount in full and never the star, and each token's remove button, then "Clear
/// all", then the sort menu. Voice Control answers to a quick chip by its facet. It sits on the theme's bar surface;
/// its spacing comes from ``FilterBarTokens``.
///
/// It writes to the log under "ui.filter-bar": at info a person opening the filters, opening a quick facet, by its
/// chip's position, removing a token, by position, and clearing all, with how many applied; at debug how many apply,
/// as the bar shows and as that changes. Never a facet, an option or a title. Each token also writes its own removal
/// under "ui.filter-token".
///
/// Don't use it to choose filters: that's a ``FilterSheet``, with every facet, or with one where a quick chip opens
/// it.
///
/// - Made of: an ``IconButton`` with its count, a chip button for each quick facet and a ``FilterToken`` for each
///   other filter in a sideways scroll, a `Button` in ``TextButtonStyle``, and the app's sort menu, such as a
///   ``SortMenu``, on the bar `surface(_:)`.
/// - Used by: an app's search and results screens.
public struct FilterBar<Sort: View>: View {
    private let selection: Binding<FilterSelection>
    private let facets: [FilterFacet]
    private let quickFacets: [FilterFacet.ID]
    private let onShowFilters: () -> Void
    private let onShowFacet: (FilterFacet) -> Void
    private let sort: Sort

    /// Creates a filter bar with a sort menu at its trailing end.
    ///
    /// - Parameters:
    ///   - selection: What the results are filtered by.
    ///   - facets: Every facet the app offers, which name the tokens.
    ///   - onShowFilters: What the filters button does: show the app's filters.
    ///   - sort: The app's sort menu, such as a ``SortMenu``.
    public init(
        selection: Binding<FilterSelection>,
        facets: [FilterFacet],
        onShowFilters: @escaping () -> Void,
        @ViewBuilder sort: () -> Sort
    ) {
        self.init(
            selection: selection,
            facets: facets,
            quickFacets: [],
            onShowFilters: onShowFilters,
            onShowFacet: { _ in },
            sort: sort
        )
    }

    /// Creates a filter bar with a quick chip for each of `quickFacets`, and a sort menu at its trailing end.
    ///
    /// - Parameters:
    ///   - selection: What the results are filtered by.
    ///   - facets: Every facet the app offers, which name the tokens.
    ///   - quickFacets: The identifiers of the facets people reach for most, such as a price and a switch, in the
    ///     order their chips show; one the bar's `facets` don't have is left out.
    ///   - onShowFilters: What the filters button does: show the app's filters.
    ///   - onShowFacet: What a quick chip does: show its facet alone, such as in a ``FilterSheet`` of that facet.
    ///   - sort: The app's sort menu, such as a ``SortMenu``.
    public init(
        selection: Binding<FilterSelection>,
        facets: [FilterFacet],
        quickFacets: [FilterFacet.ID],
        onShowFilters: @escaping () -> Void,
        onShowFacet: @escaping (FilterFacet) -> Void,
        @ViewBuilder sort: () -> Sort
    ) {
        self.selection = selection
        self.facets = facets
        self.quickFacets = quickFacets
        self.onShowFilters = onShowFilters
        self.onShowFacet = onShowFacet
        self.sort = sort()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = FilterBarMetrics(theme.components.filterBar, in: theme)
        let applied = selection.wrappedValue.appliedCount
        let quickChips = FilterBarLook.quickChips(selection.wrappedValue, facets: facets, quickFacets: quickFacets)
        let tokens = FilterBarLook.tokens(selection.wrappedValue, facets: facets, skipping: quickFacets)
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        line {
            HStack(spacing: metrics.spacing) {
                IconButton(
                    title: Text(KitWords.filters),
                    systemImage: FilterBarLook.filtersSymbol,
                    style: .secondary,
                    role: nil,
                    badge: FilterBarLook.badge(applied: applied)
                ) {
                    FilterBarLook.showFilters(events: FilterBarEvents(log: log), onShowFilters: onShowFilters)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: metrics.spacing) {
                        ForEach(Array(quickChips.enumerated()), id: \.element.id) { index, chip in
                            FilterBarQuickChip(chip: chip) {
                                FilterBarLook.showFacet(
                                    chip.facet,
                                    at: index,
                                    events: FilterBarEvents(log: log),
                                    onShowFacet: onShowFacet
                                )
                            }
                        }
                        ForEach(Array(tokens.enumerated()), id: \.element.id) { index, token in
                            FilterToken(
                                title: token.title,
                                reading: token.reading,
                                name: token.name,
                                systemImage: token.symbol,
                                id: token.facetID
                            ) {
                                FilterBarLook.remove(
                                    token,
                                    at: index,
                                    from: selection,
                                    facets: facets,
                                    events: FilterBarEvents(log: log)
                                )
                            }
                        }
                        if applied > 0 {
                            Button {
                                FilterBarLook.clearAll(selection, events: FilterBarEvents(log: log))
                            } label: {
                                Text(KitWords.clearAll)
                            }
                            .buttonStyle(TextButtonStyle())
                        }
                    }
                    .textMarkRoom()
                }
                .scrollIndicators(.hidden)
            }
            sort
        }
        .padding(metrics.padding)
        .surface(.bar)
        .onAppear {
            FilterBarEvents(log: log).appliedCount(applied)
        }
        .onChange(of: applied) { _, applied in
            FilterBarEvents(log: log).appliedCount(applied)
        }
    }
}

extension FilterBar where Sort == EmptyView {
    /// Creates a filter bar without a sort menu.
    ///
    /// - Parameters:
    ///   - selection: What the results are filtered by.
    ///   - facets: Every facet the app offers, which name the tokens.
    ///   - onShowFilters: What the filters button does: show the app's filters.
    public init(selection: Binding<FilterSelection>, facets: [FilterFacet], onShowFilters: @escaping () -> Void) {
        self.init(selection: selection, facets: facets, onShowFilters: onShowFilters) {
            EmptyView()
        }
    }
}

/// What tells one of a filter bar's tokens from the others: its facet and its option, kept apart. Joined into one
/// string, a facet "size" with an option "eu.42" and a facet "size.eu" with an option "42" would be one token.
struct FilterBarTokenID: Hashable {
    /// The facet it filters by.
    let facetID: String
    /// The option chosen, or nil for a facet of another kind.
    let optionID: String?
}

/// Which tokens a filter bar shows, what VoiceOver hears of it, and what its buttons do.
enum FilterBarLook {
    /// One filter that applies, as a token: an option chosen, or a facet with a choice of another kind.
    struct Token: Identifiable {
        /// The facet it filters by.
        let facetID: String
        /// The option chosen, or nil for a facet of another kind.
        let optionID: String?
        /// What it shows: the option's title, a range's or a rating's value, or a switch's facet's title.
        let title: Text
        /// What its remove button names: the option's title, or the facet's.
        let name: Text
        /// What VoiceOver hears of it in place of its title, for a range or a rating: its facet's title, then the
        /// choice, "Price, From 500 to 2,000"; nil for an option or a switch, whose title says it.
        let reading: ViewAccessibility.Words?
        /// The symbol before its title, which VoiceOver skips: a rating's star; none for any other.
        var symbol: String?

        /// Its facet and option, which no other token of the bar shares.
        var id: FilterBarTokenID {
            FilterBarTokenID(facetID: facetID, optionID: optionID)
        }
    }

    /// The symbol of the filters button.
    static let filtersSymbol = "line.3.horizontal.decrease"

    /// "3 applied": how many filters apply, in the form the number needs.
    static func appliedWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) applied",
            bundle: #bundle,
            comment: "VoiceOver's value for the button that opens the filters: how many filters apply, such as 3."
        )
    }

    /// The filters button's count: how many filters apply, which VoiceOver reads as "3 applied".
    static func badge(applied: Int) -> IconButtonBadge {
        IconButtonBadge(count: applied, spoken: .kit(appliedWords(applied)))
    }

    /// What VoiceOver hears of the filters button: "Filters", then how many apply, where any do.
    static func filtersAccessibility(applied: Int) -> ViewAccessibility {
        IconButton.accessibility(title: Text(KitWords.filters), badge: badge(applied: applied))
    }

    /// The tokens for what `selection` chooses among `facets`, in the order of `facets`, but for the quick facets
    /// `skipping`, whose chips show their choice: for a facet of options, each option chosen, in the order of its
    /// options; for a range or a rating, one token titled by the choice (``FacetChoiceWords``) and named by the facet;
    /// for a switch turned on, one token, titled by the facet.
    static func tokens(
        _ selection: FilterSelection,
        facets: [FilterFacet],
        skipping quickFacets: [FilterFacet.ID] = []
    ) -> [Token] {
        facets.filter { !quickFacets.contains($0.id) }.flatMap { facet -> [Token] in
            let choice = selection.choice(for: facet)
            switch (facet.kind, choice) {
            case (_, nil):
                return []
            case (.options(let options, _, _), .options(let chosen)?):
                return options.filter { chosen.contains($0.id) }.map { option in
                    Token(facetID: facet.id, optionID: option.id, title: option.title, name: option.title, reading: nil)
                }
            default:
                let words = FacetChoiceWords(choice, in: facet)
                return [Token(
                    facetID: facet.id,
                    optionID: nil,
                    title: words?.shown ?? facet.title,
                    name: facet.title,
                    reading: words?.reading(after: facet.title),
                    symbol: words?.symbol
                )]
            }
        }
    }

    /// What a token's remove button does: writes it, by the token's position, then clears its option, or its facet.
    static func remove(
        _ token: Token,
        at index: Int,
        from selection: Binding<FilterSelection>,
        facets: [FilterFacet],
        events: FilterBarEvents
    ) {
        guard let facet = facets.first(where: { $0.id == token.facetID }) else { return }
        events.tokenRemoved(index: index)
        if let optionID = token.optionID {
            selection.wrappedValue.toggleOption(optionID, in: facet)
        } else {
            selection.wrappedValue.set(nil, for: facet)
        }
    }

    /// What "Clear all" does: writes it, with how many applied, then clears every filter.
    static func clearAll(_ selection: Binding<FilterSelection>, events: FilterBarEvents) {
        events.clearedAll(count: selection.wrappedValue.appliedCount)
        selection.wrappedValue.removeAll()
    }

    /// What the filters button does: writes it, then runs `onShowFilters`.
    static func showFilters(events: FilterBarEvents, onShowFilters: () -> Void) {
        events.filtersOpened()
        onShowFilters()
    }
}

/// A filter bar's spacing where it's drawn: its tokens over the theme's.
struct FilterBarMetrics: Hashable {
    /// The space between the button, the tokens and the sort menu.
    let spacing: CGFloat
    /// The space around them, inside the bar.
    let padding: CGFloat

    /// The metrics of a filter bar with `tokens` in `theme`.
    init(_ tokens: FilterBarTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
    }
}

/// What a filter bar writes to the log, under "ui.filter-bar": a person opening the filters, opening a quick facet, by
/// its chip's position, removing a token, by position, and clearing all; and how many filters apply. Never a facet,
/// an option or a title.
struct FilterBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.filter-bar"

    /// Events written to `log`, under the filter bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the filters.
    func filtersOpened() {
        log.info("filtersOpened")
    }

    /// A person opened the quick facet whose chip is at `index`.
    func quickFacetOpened(index: Int) {
        log.info("quickFacetOpened index=\(index)")
    }

    /// A person removed the token at `index`.
    func tokenRemoved(index: Int) {
        log.info("tokenRemoved index=\(index)")
    }

    /// A person cleared every filter, `count` of them.
    func clearedAll(count: Int) {
        log.info("clearedAll count=\(count)")
    }

    /// `count` filters apply, as the bar shows or as that changes.
    func appliedCount(_ count: Int) {
        log.debug("appliedCount count=\(count)")
    }
}

#Preview("Filter bar") {
    @Previewable @State var selection: FilterSelection = {
        var selection = FilterSelection()
        selection.set(.toggledOn, for: FilterFacet(id: "cod", title: Text(verbatim: "Pay on delivery"), kind: .toggle))
        return selection
    }()
    @Previewable @State var order = "relevance"
    let facets = [FilterFacet(id: "cod", title: Text(verbatim: "Pay on delivery"), kind: .toggle)]
    let orders = [SortMenu.Option(id: "relevance", title: Text(verbatim: "Relevance"))]
    ThemesPreview {
        FilterBar(selection: $selection, facets: facets) {} sort: {
            SortMenu(options: orders, selection: $order)
        }
        .frame(width: 360)
    }
}
