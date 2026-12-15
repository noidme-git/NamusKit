import NamusKitCore
import SwiftUI

/// A long list people search and choose from, such as communities, languages, brands or countries: one option, or
/// several, up to a limit where the app sets one.
///
/// The app passes its options as ``FilterFacet/Option``s, each with the words a person may type to find it, its
/// ``FilterFacet/Option/searchTerms``, such as its name in two scripts. The list keeps what's typed in its search and
/// shows, in the app's order, the options whose words hold every word typed, whatever their case or accents. Options
/// that stand alone, such as "Doesn't matter", show whatever is searched, so they can always be chosen, and choosing
/// one clears the others, by the kit's one rule for options. Where a search finds nothing else, the list says so.
///
/// With several allowed, "Clear all" clears every choice, and a `limit` caps how many: past it a tap is refused with
/// the theme's warning haptic and an announcement, "You can choose up to 5", and "3 of 5" shows beside the title. With
/// one allowed, a tap moves the choice, and a tap on the chosen row keeps it, as a radio button does. An option that
/// can't be chosen now is dimmed and says "Unavailable"; once chosen, it can still be cleared where several may be.
///
/// ```swift
/// OptionSearchList("Mother tongue", options: languages.map { language in
///     FilterFacet.Option(id: language.id, title: Text(language.name), searchTerms: [language.name, language.native])
/// }, selection: $motherTongues, limit: 5)
/// ```
///
/// It fills the space it's given, such as a sheet: the title and the search stay at its top while the rows scroll
/// under them, and every part starts at the leading edge, so it mirrors in right-to-left languages.
///
/// - States: none, one or several chosen; one that stands alone chosen; searching; nothing found; at the limit;
///   unavailable options.
/// - Interactions: typing in the search; a tap on a row chooses or clears it; "Clear all".
///
/// VoiceOver reads the list as a container named by its title, then the count and "Clear all", the search, and each
/// row as one button, its words then why it can't be chosen, heard as selected while it's chosen. Each row shows the
/// theme's focus ring under a keyboard and takes taps across its whole width, at least the theme's row height tall.
/// Its spacing comes from ``OptionSearchListTokens``.
///
/// It writes to the log under "ui.option-search-list": at notice how many options it has as it appears; at info each
/// option a person chooses or clears, by its place among the app's options, one that stands alone chosen, and "Clear
/// all", with how many it cleared; at warning a tap refused at the limit; at debug how many are chosen whenever that
/// changes, and a search that finds nothing. Never an option's words or identifier, or what was typed. Its search
/// field writes its own under "ui.search-field".
///
/// Don't use it for a short choice that fits on chips, such as a size: that's a ``ChipGroup``. Don't use it for a few
/// rows that carry content of the app's own, such as how to pay: that's a ``ChoiceGroup``.
///
/// - Made of: a ``SearchField``; a ``ChoiceRow`` for each option shown, between ``Separator``s on the card
///   `surface(_:)`; an ``EmptyState`` where nothing is found; and above them the title and the count in text roles,
///   with a ``TextMarkRoom``, and "Clear all" in the ``TextButtonStyle``.
/// - Used by: an app's filters, preferences and pickers of long lists, such as communities, languages or countries.
public struct OptionSearchList: View {
    private let title: Text
    private let options: [FilterFacet.Option]
    private let selection: OptionSelection<String>

    /// Creates a list of which several options may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Mother tongue".
    ///   - options: The app's options, in order, each with the words it's found by.
    ///   - selection: The identifiers of the chosen options.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(title: Text(titleKey), options: options, selection: .multiple(selection, limit: limit))
    }

    /// Creates a list of which several options may be chosen, titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(title: title, options: options, selection: .multiple(selection, limit: limit))
    }

    /// Creates a list of which one option may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Country".
    ///   - options: The app's options, in order, each with the words it's found by.
    ///   - selection: The identifier of the chosen option; nil for none.
    public init(_ titleKey: LocalizedStringKey, options: [FilterFacet.Option], selection: Binding<String?>) {
        self.init(title: Text(titleKey), options: options, selection: .single(selection))
    }

    /// Creates a list of which one option may be chosen, titled by a `Text` you have formatted or styled.
    public init(_ title: Text, options: [FilterFacet.Option], selection: Binding<String?>) {
        self.init(title: title, options: options, selection: .single(selection))
    }

    /// A list titled `title` of `options`, choosing into `selection`, with `query` typed in its search to begin with.
    init(title: Text, options: [FilterFacet.Option], selection: OptionSelection<String>, query: String = "") {
        self.title = title
        self.options = options
        self.selection = selection
        _query = State(initialValue: query)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var query: String
    @State private var refusals = 0

    /// The list.
    public var body: some View {
        let metrics = OptionSearchListMetrics(theme.components.optionSearchList, in: theme)
        let chosen = selection.chosen
        let search = SearchQuery(query, locale: locale)
        let rows = OptionSearchListLook.rows(options, query: search)
        let findsNothing = OptionSearchListLook.findsNothing(rows, query: search)
        VStack(alignment: .leading, spacing: metrics.spacing) {
            header(chosen: chosen, metrics: metrics)
            SearchField(Text(KitWords.search), text: $query)
            ScrollView {
                VStack(spacing: metrics.spacing) {
                    if !rows.isEmpty {
                        LazyVStack(spacing: 0) {
                            ForEach(Array(rows.enumerated()), id: \.element.id) { position, row in
                                if position > 0 {
                                    Separator()
                                }
                                choiceRow(row, isSelected: chosen.contains(row.option.id), metrics: metrics)
                            }
                        }
                        .surface(.card)
                    }
                    if findsNothing {
                        EmptyState(KitWords.nothingFound, systemImage: "magnifyingglass")
                    }
                }
            }
        }
        .viewAccessibility(OptionSearchListLook.accessibility(title: title))
        .haptic(.warning, trigger: refusals)
        .onAppear {
            let events = OptionSearchListEvents(log: log)
            events.shown(optionCount: options.count)
            if findsNothing {
                events.nothingFound()
            }
        }
        .onChange(of: chosen.count) { _, count in
            OptionSearchListEvents(log: log).chosenCount(count)
        }
        .onChange(of: findsNothing) { _, findsNothing in
            if findsNothing {
                OptionSearchListEvents(log: log).nothingFound()
            }
        }
    }

    /// The title, with how many are chosen of the most that may be, and "Clear all" while several are chosen: side by
    /// side, or stacked at accessibility text sizes, as every such header is.
    private func header(chosen: Set<String>, metrics: OptionSearchListMetrics) -> some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: metrics.spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        return layout {
            title
                .textRole(.label)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .viewAccessibility(.hidden)
            if let limit = selection.limit {
                OptionSearchListLook.count(chosen.count, of: limit)
                    .monospacedDigit()
                    .textRole(.secondary)
            }
            if OptionSearchListLook.showsClearAll(selection) {
                Button {
                    OptionSearchListLook.clearAll(selection, events: OptionSearchListEvents(log: log))
                } label: {
                    Text(KitWords.clearAll)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .textMarkRoom([.top, .horizontal])
    }

    /// The row for `row`'s option: its words and the app's count, its mark, and why it can't be chosen, choosing it
    /// by the list's rule, or refusing past the limit with a haptic and an announcement.
    private func choiceRow(
        _ row: OptionSearchListRow,
        isSelected: Bool,
        metrics: OptionSearchListMetrics
    ) -> some View {
        let reason = OptionSearchListLook.reason(row.option)
        return ChoiceRow(
            isSelected: isSelected,
            style: selection.allowsMultiple ? .multiple : .single,
            disabledReason: reason,
            isTakingTaps: ChoiceRowLook.isTakingTaps(
                isEnabled: reason == nil,
                isSelected: isSelected,
                allowsMultiple: selection.allowsMultiple
            ),
            index: row.index,
            padding: metrics.padding,
            spacing: metrics.spacing
        ) {
            let outcome = OptionSearchListLook.toggle(
                row.option.id,
                at: row.index,
                selection: selection,
                options: options,
                events: OptionSearchListEvents(log: log)
            )
            if case .refused = outcome {
                refusals += 1
            }
            outcome.announce(in: locale, through: announcer)
        } content: {
            HStack(alignment: .firstTextBaseline, spacing: metrics.spacing) {
                row.option.title
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count = row.option.count {
                    Text(count, format: .number)
                        .monospacedDigit()
                        .textRole(.secondary)
                }
            }
        }
    }
}

#Preview("Option search list") {
    @Previewable @State var languages: Set<String> = ["any"]
    @Previewable @State var country: String? = "in"
    let options = [
        FilterFacet.Option(id: "any", title: Text(verbatim: "Doesn't matter"), isExclusive: true),
        FilterFacet.Option(id: "hi", title: Text(verbatim: "Hindi"), searchTerms: ["Hindi", "हिन्दी"]),
        FilterFacet.Option(id: "ta", title: Text(verbatim: "Tamil"), count: 120, searchTerms: ["Tamil", "தமிழ்"]),
        FilterFacet.Option(id: "te", title: Text(verbatim: "Telugu"), isEnabled: false, searchTerms: ["Telugu"])
    ]
    let countries = [
        FilterFacet.Option(id: "in", title: Text(verbatim: "India"), searchTerms: ["India", "भारत"]),
        FilterFacet.Option(id: "np", title: Text(verbatim: "Nepal"), searchTerms: ["Nepal"])
    ]
    return ThemesPreview {
        HStack(alignment: .top, spacing: 16) {
            OptionSearchList(Text(verbatim: "Mother tongue"), options: options, selection: $languages, limit: 3)
            OptionSearchList(Text(verbatim: "Country"), options: countries, selection: $country)
        }
        .frame(width: 600, height: 420)
    }
}
