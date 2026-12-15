import NamusKitCore
import SwiftUI

/// The bar above results that shows what they're filtered by: a button that opens the app's filters, with how many
/// apply, a token for each filter that can be removed, "Clear all", and the app's sort menu.
///
/// It reads the app's ``FilterSelection`` against its ``FilterFacet``s, in the order of the facets: each option chosen
/// is a ``FilterToken`` titled by the option, in the order of its facet's options, and each other facet with a choice,
/// such as a price range or "Pay on delivery", is one token titled by the facet. Removing a token clears its option
/// or its facet; "Clear all" clears every one. The filters button carries a ``Badge`` with how many facets apply; a
/// tap on the badge is the button's. The tokens scroll sideways on one line from the leading edge, so they mirror in
/// right-to-left languages, and the sort menu stays at the trailing end; at the accessibility text sizes it goes under
/// the tokens, so they keep the bar's width.
///
/// ```swift
/// FilterBar(selection: $filters, facets: facets) {
///     isShowingFilters = true
/// } sort: {
///     SortMenu(options: orders, selection: $order)
/// }
/// ```
///
/// - States: no filters; filters applied, as tokens and a count.
/// - Interactions: the filters button runs `onShowFilters`; a token's remove button clears it; "Clear all" clears
///   every filter.
///
/// VoiceOver reads the filters button, "Filters, 3 applied", then each token's remove button, then "Clear all", then
/// the sort menu. It sits on the theme's bar surface; its spacing comes from ``FilterBarTokens``.
///
/// It writes to the log under "ui.filter-bar": at info a person opening the filters, removing a token, by position,
/// and clearing all, with how many applied; at debug how many apply, as the bar shows and as that changes. Never a
/// facet, an option or a title. Each token also writes its own removal under "ui.filter-token".
///
/// Don't use it to choose filters: that's the app's filters sheet, built of ``ChipGroup``s, ``ChoiceGroup``s and
/// ``RangeSlider``s.
///
/// - Made of: an ``IconButton`` with a ``Badge``, a ``FilterToken`` for each filter in a sideways scroll, a `Button` in
///   ``TextButtonStyle``, and the app's sort menu, such as a ``SortMenu``, on the bar `surface(_:)`.
/// - Used by: an app's search and results screens.
public struct FilterBar<Sort: View>: View {
    private let selection: Binding<FilterSelection>
    private let facets: [FilterFacet]
    private let onShowFilters: () -> Void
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
        self.selection = selection
        self.facets = facets
        self.onShowFilters = onShowFilters
        self.sort = sort()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = FilterBarMetrics(theme.components.filterBar, in: theme)
        let applied = selection.wrappedValue.appliedCount
        let tokens = FilterBarLook.tokens(selection.wrappedValue, facets: facets)
        let line = theme.sideBySideLayout(spacing: metrics.spacing, stackedSpacing: metrics.spacing)
        line {
            HStack(spacing: metrics.spacing) {
                IconButton(
                    Text(FilterBarLook.filtersWords),
                    systemImage: FilterBarLook.filtersSymbol,
                    style: .secondary
                ) {
                    FilterBarLook.showFilters(events: FilterBarEvents(log: log), onShowFilters: onShowFilters)
                }
                .viewAccessibility(FilterBarLook.filtersAccessibility(applied: applied))
                .overlay(alignment: .topTrailing) {
                    // A mark on the button, never a target of its own: a tap on it is the button's.
                    Badge(count: applied)
                        .viewAccessibility(.hidden)
                        .allowsHitTesting(false)
                }
                ScrollView(.horizontal) {
                    HStack(spacing: metrics.spacing) {
                        ForEach(Array(tokens.enumerated()), id: \.element.id) { index, token in
                            FilterToken(token.title, id: token.facetID) {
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

/// Which tokens a filter bar shows, what VoiceOver hears of it, and what its buttons do.
enum FilterBarLook {
    /// One filter that applies, as a token: an option chosen, or a facet with a choice of another kind.
    struct Token: Identifiable {
        /// What tells one token from the others: its facet and its option, kept apart. Joined into one string, a
        /// facet "size" with an option "eu.42" and a facet "size.eu" with an option "42" would be one token.
        struct ID: Hashable {
            /// The facet it filters by.
            let facetID: String
            /// The option chosen, or nil for a facet of another kind.
            let optionID: String?
        }

        /// The facet it filters by.
        let facetID: String
        /// The option chosen, or nil for a facet of another kind.
        let optionID: String?
        /// The option's title, or the facet's.
        let title: Text

        /// Its facet and option, which no other token of the bar shares.
        var id: ID {
            ID(facetID: facetID, optionID: optionID)
        }
    }

    /// The symbol of the filters button.
    static let filtersSymbol = "line.3.horizontal.decrease"

    /// "Filters": the name of the button that opens the app's filters.
    static var filtersWords: LocalizedStringResource {
        LocalizedStringResource(
            "Filters",
            bundle: #bundle,
            comment: "The name of the button above results that opens the filters people narrow them by."
        )
    }

    /// "3 applied": how many filters apply, in the form the number needs.
    static func appliedWords(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) applied",
            bundle: #bundle,
            comment: "VoiceOver's value for the button that opens the filters: how many filters apply, such as 3."
        )
    }

    /// What VoiceOver hears of the filters button besides its name: how many apply, where any do.
    static func filtersAccessibility(applied: Int) -> ViewAccessibility {
        ViewAccessibility(value: applied > 0 ? .kit(appliedWords(applied)) : nil)
    }

    /// The tokens for what `selection` chooses among `facets`, in the order of `facets`: for a facet of options, each
    /// option chosen, in the order of its options; for any other facet with a choice, one token, titled by the facet.
    static func tokens(_ selection: FilterSelection, facets: [FilterFacet]) -> [Token] {
        facets.flatMap { facet -> [Token] in
            switch (facet.kind, selection.choice(for: facet)) {
            case (_, nil):
                return []
            case (.options(let options, _, _), .options(let chosen)?):
                return options.filter { chosen.contains($0.id) }.map { option in
                    Token(facetID: facet.id, optionID: option.id, title: option.title)
                }
            default:
                return [Token(facetID: facet.id, optionID: nil, title: facet.title)]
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

/// What a filter bar writes to the log, under "ui.filter-bar": a person opening the filters, removing a token, by
/// position, and clearing all; and how many filters apply. Never a facet, an option or a title.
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
