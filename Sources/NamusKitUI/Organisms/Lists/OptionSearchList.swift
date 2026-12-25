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
/// Give every other option its words: one without any shows while nothing is typed, but no search finds it, so the
/// list writes a warning with how many such options it has.
///
/// With several allowed, "Clear All" clears every choice, and a `limit` caps how many: past it a tap is refused with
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
/// Where the options have a ``FilterFacet/OptionGroup``, such as the countries under each letter, the list shows each
/// group under its heading, on a card of its own, in the app's order, and a search keeps the groups of what it finds.
/// Where two or more groups have an index title, an index of them runs down the trailing edge: a tap or a drag on it
/// jumps to a group. VoiceOver reads each heading as a heading, and the index as one adjustable element, "Index",
/// that jumps a group at each swipe. A jump is written at debug, with its place in the index.
///
/// It fills the space it's given, such as a sheet: the title and the search stay at its top while the rows scroll
/// under them, or, at accessibility text sizes, scroll with them, so large words never take the screen; every part
/// starts at the leading edge, so it mirrors in right-to-left languages.
///
/// - States: none, one or several chosen; one that stands alone chosen; searching; nothing found; at the limit;
///   unavailable options; in groups, with an index or without.
/// - Interactions: typing in the search; a tap on a row chooses or clears it; "Clear All"; a tap or a drag on the
///   index.
///
/// VoiceOver reads the list as a container named by its title, with how many are chosen, such as "3 chosen", where
/// several may be with no limit, then the count and "Clear All", the search, and each row as one button, its words
/// then why it can't be chosen, heard as selected while it's chosen. Each row shows the theme's focus ring under a
/// keyboard and takes taps across its whole width, at least the theme's row height tall. Its spacing comes from
/// ``OptionSearchListTokens``.
///
/// It writes to the log under "ui.option-search-list": at notice how many options it has as it appears; at info each
/// option a person chooses or clears, by its place among the app's options, one that stands alone chosen, and "Clear
/// All", with how many it cleared; at warning a tap refused at the limit, and how many options no search can find, as
/// it appears and as that changes, where any; at debug how many are chosen whenever that changes, and a search that
/// finds nothing. Never an option's words or identifier, or what was typed. Its search field writes its own under
/// "ui.search-field".
///
/// Don't use it for a short choice that fits on chips, such as a size: that's a ``ChipGroup``. Don't use it for a few
/// rows that carry content of the app's own, such as how to pay: that's a ``ChoiceGroup``. Don't use it to choose
/// people: that's a ``PeoplePicker``, which searches and chooses the same way, and shows faces and who's chosen.
///
/// - Made of: the kit's one list people search, as ``PeoplePicker`` is: a ``SearchField``; a ``ChoiceRow`` for each
///   option shown, between ``Separator``s on the card `surface(_:)`, a card for each group under its
///   ``SectionHeader``, with an index of words in the accent's colour; an ``EmptyState`` where nothing is found; and
///   above them the title and the count in text roles, with a ``TextMarkRoom``, and "Clear All" in the
///   ``TextButtonStyle``.
/// - Used by: ``FacetSection``, and an app's filters, preferences and pickers of long lists, such as communities,
///   languages or countries.
public struct OptionSearchList: View {
    private let title: Text
    private let options: [FilterFacet.Option]
    private let selection: OptionSelection<String>
    private let query: String

    /// Creates a list of which several options may be chosen, titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What's chosen, such as "Mother tongue".
    ///   - options: The app's options, in order. Each that doesn't stand alone needs the words it's found by: no search
    ///     finds one without, and the list writes a warning with how many it has.
    ///   - selection: The identifiers of the chosen options.
    ///   - limit: How many may be chosen at most; nil, the default, for any number.
    public init(
        _ titleKey: LocalizedStringKey,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(titleKey), options: options, selection: selection, limit: limit)
    }

    /// Creates a list of which several options may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(titleResource), options: options, selection: selection, limit: limit)
    }

    /// Creates a list of which several options may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        options: [FilterFacet.Option],
        selection: Binding<Set<String>>,
        limit: Int? = nil
    ) {
        self.init(Text(title), options: options, selection: selection, limit: limit)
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
    ///   - options: The app's options, in order. Each that doesn't stand alone needs the words it's found by: no search
    ///     finds one without, and the list writes a warning with how many it has.
    ///   - selection: The identifier of the chosen option; nil for none.
    public init(_ titleKey: LocalizedStringKey, options: [FilterFacet.Option], selection: Binding<String?>) {
        self.init(Text(titleKey), options: options, selection: selection)
    }

    /// Creates a list of which one option may be chosen, titled by a localized string resource.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, options: [FilterFacet.Option], selection: Binding<String?>) {
        self.init(Text(titleResource), options: options, selection: selection)
    }

    /// Creates a list of which one option may be chosen, titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, options: [FilterFacet.Option], selection: Binding<String?>) {
        self.init(Text(title), options: options, selection: selection)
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
        self.query = query
    }

    @Environment(\.resolvedTheme) private var theme

    /// The list.
    public var body: some View {
        let metrics = OptionSearchListMetrics(theme.components.optionSearchList, in: theme)
        SearchableChoiceList(
            title: title,
            options: options,
            selection: selection,
            events: OptionSearchListEvents.self,
            query: query,
            spacing: metrics.spacing,
            padding: metrics.padding
        ) {
            EmptyView()
        } row: { option in
            HStack(alignment: .firstTextBaseline, spacing: metrics.spacing) {
                option.title
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let count = option.count {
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
