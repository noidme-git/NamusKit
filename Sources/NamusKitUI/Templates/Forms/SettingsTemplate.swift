import NamusKitCore
import SwiftUI

/// A page of settings: the person's own row at the top, then sections of rows, each a setting, grouped as the app
/// gives them.
///
/// The app passes its sections, as SwiftUI `Section`s with their headers and footers, in the order it wants them; the
/// template draws each section's rows together on the theme's card surface with a line between them, its header above
/// the card, read as a heading, and its footer under it as a footnote. A row is the app's view, such as a ``ListRow``
/// with an ``IconTile`` and a toggle, a value or a chevron, and lays out again at accessibility text sizes as the row
/// does. A button or link in a row is drawn as the row: its label at the row's full width, taking taps all over, with
/// the theme's focus ring. A row that opens a page shows a chevron at its trailing edge,
/// `Icon(systemImage: "chevron.forward")`, which turns with the reading direction. Each other part is a slot the app
/// fills or leaves out:
///
/// - `header`: the person's own row, such as their photo and name, on a card above the sections.
/// - `empty`: what shows when a search finds no settings, such as an ``EmptyState``.
/// - `failure`: what shows when settings failed to load.
///
/// A section the app makes collapsible, with `collapsibleSection(isExpanded:)`, has its header drawn as a
/// ``DisclosureRow``, which opens and closes it: for settings people rarely change, which can start closed.
///
/// Given `searchText`, the page has the system's search field. The app filters: while people search, it passes the
/// sections with the rows that match, and the template leaves the header out, so only what was found shows, or the
/// `empty` content where nothing was. A collapsible section shows the rows found in it too, under its header as any
/// section's, whether it was open or closed; once the search ends it's as the app's binding left it. While the app's
/// phase is offline, the bar that says so stays over either.
///
/// ```swift
/// SettingsTemplate(searchText: $query) {
///     Section {
///         NavigationLink { NotificationSettings() } label: {
///             ListRow("Notifications") {
///                 IconTile(Icon(systemImage: "bell.badge"), fill: .danger)
///             } trailing: {
///                 Icon(systemImage: "chevron.forward")
///             }
///         }
///     }
///     Section {
///         Toggle(isOn: $settings.readReceipts) { ListRow("Read receipts") }
///     } footer: {
///         Text("Turn off to keep others from seeing when you've read their messages.")
///     }
/// } header: {
///     NavigationLink { Profile() } label: { ProfileRow(me) }
/// } empty: {
///     EmptyState("No settings found", systemImage: "magnifyingglass")
/// }
/// ```
///
/// VoiceOver reads the template as a container: the header, then each section's header as a heading, so the rotor
/// moves from section to section, its rows and its footer. The template writes to the log under
/// "ui.settings-template": at notice when it appears and goes and as the app's phase changes, but not as a search
/// finds nothing; at info each tap on a row's button or link, by its section's position and its own, and each
/// collapsible section opened or closed, by its position; and at debug how many rows a search found, as it starts and
/// each time that changes. Never what was typed or a row's words.
///
/// Only a row's buttons and links are written: a toggle, a picker or a stepper in a row writes nothing here, so the app
/// writes the setting it changes. A button the app gives a style of its own keeps it, and its taps aren't written
/// either: give a row's button or link no style. A kit row that's a button keeps its own style and writes its own tap,
/// so the template doesn't write it again: a ``PlaceRow``, a ``ThreadRow``, a ``CallRow`` or a ``NotificationRow``
/// under its own category, and a row of a ``ChoiceGroup``, an ``OptionSearchList`` or a ``PeoplePicker`` under its
/// list's.
///
/// - Made of: the template frame, a scroll view of the header and the grouped sections on the theme's card surface,
///   with a ``Separator`` between rows and a ``DisclosureRowStyle`` header for a collapsible one, `searchable`,
///   ``SkeletonBlock``s while loading, a ``Banner`` in the bar style while offline, and the theme's background
///   surface.
/// - Used by: an app's settings, privacy, notification and account pages.
public struct SettingsTemplate<Sections: View, Header: View, Empty: View, Failure: View>: View {
    private let searchText: Binding<String>?
    private let prompt: Text?
    private let phase: ContentPhase
    private let sections: Sections
    private let header: Header
    private let empty: Empty
    private let failure: Failure

    /// Creates a settings page without a search.
    ///
    /// - Parameters:
    ///   - phase: What the settings are doing: loaded by default.
    ///   - sections: The sections, as `Section`s with their headers and footers, in the order they show.
    ///   - header: The person's own row, on a card above the sections. None by default.
    ///   - failure: What shows when the settings failed to load. Nothing by default.
    public init(
        phase: ContentPhase = .loaded,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) where Empty == EmptyView {
        searchText = nil
        prompt = nil
        self.phase = phase
        self.sections = sections()
        self.header = header()
        empty = EmptyView()
        self.failure = failure()
    }

    /// Creates a settings page people can search.
    ///
    /// - Parameters:
    ///   - searchText: What people typed in the search field; empty while they aren't searching.
    ///   - prompt: The words in the empty search field; the system's by default.
    ///   - phase: What the settings are doing: loaded by default.
    ///   - sections: The sections, as `Section`s with their headers and footers, in the order they show: while people
    ///     search, only the rows that match.
    ///   - header: The person's own row, on a card above the sections, left out while people search. None by default.
    ///   - empty: What shows when a search finds nothing. Nothing by default.
    ///   - failure: What shows when the settings failed to load. Nothing by default.
    public init(
        searchText: Binding<String>,
        prompt: Text? = nil,
        phase: ContentPhase = .loaded,
        @ViewBuilder sections: () -> Sections,
        @ViewBuilder header: () -> Header = { EmptyView() },
        @ViewBuilder empty: () -> Empty = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.searchText = searchText
        self.prompt = prompt
        self.phase = phase
        self.sections = sections()
        self.header = header()
        self.empty = empty()
        self.failure = failure()
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The settings page.
    public var body: some View {
        let isSearching = SettingsTemplateLook.isSearching(searchText?.wrappedValue)
        Group(sections: sections) { configurations in
            let search = SettingsTemplateSearch(
                isSearching: isSearching,
                rowCount: TemplateSectionsLook.rowCount(configurations.map(\.content.count))
            )
            TemplateFrame(
                SettingsTemplateEvents.self,
                phase: SettingsTemplateLook.framePhase(phase, search: search),
                loggedPhase: phase,
                refresh: nil
            ) { arrangement in
                ScrollView {
                    VStack(alignment: .leading, spacing: theme.spacing.large) {
                        if !isSearching {
                            TemplateGroupedRows(content: header)
                        }
                        TemplateSectionList(
                            sections: sections,
                            style: .grouped,
                            report: SettingsTemplateLook.report(log: log),
                            sectionsCollapse: !isSearching
                        )
                    }
                    .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                    .padding(.vertical, theme.spacing.large)
                }
            } placeholder: { arrangement in
                TemplateSectionsPlaceholder(style: .grouped)
                    .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                    .padding(.vertical, theme.spacing.large)
            } empty: {
                empty
            } failure: {
                failure
            } top: {
                EmptyView()
            } bottom: {
                EmptyView()
            }
            .onChange(of: search, initial: true) { _, search in
                guard search.isSearching else { return }
                SettingsTemplateEvents(log: log).searched(resultCount: search.rowCount)
            }
        }
        .modifier(TemplateSearchable(text: searchText, prompt: prompt))
    }
}

/// Where a settings page's search stands: whether people are searching, and how many rows the app's sections hold.
struct SettingsTemplateSearch: Hashable, Sendable {
    /// Whether people typed something to search for.
    let isSearching: Bool
    /// How many rows the sections hold: while searching, how many the search found.
    let rowCount: Int
}

/// The system's search field over a template, where the app gives what people type; nothing otherwise.
struct TemplateSearchable: ViewModifier {
    let text: Binding<String>?
    let prompt: Text?

    func body(content: Content) -> some View {
        if let text {
            content.searchable(text: text, prompt: prompt)
        } else {
            content
        }
    }
}

/// A settings page's rules: when people are searching, what the page shows while they do, and what its sections
/// report. Pure value code, apart from the log it's handed to write to.
enum SettingsTemplateLook {
    /// Whether `text`, what people typed in the search field, is a search: something other than spaces. Nil, for a
    /// page without a search, isn't.
    static func isSearching(_ text: String?) -> Bool {
        !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// What the frame shows of the app's `phase` while the search stands as `search`: the app's empty content where a
    /// search of loaded settings found nothing, and the app's phase otherwise.
    static func framePhase(_ phase: ContentPhase, search: SettingsTemplateSearch) -> ContentPhase {
        guard search.isSearching, search.rowCount == 0, [.loaded, .offline].contains(phase.kind) else { return phase }
        return .empty
    }

    /// What the page's sections report: each tap on a row's button or link, written to `log` by the row's place, and
    /// each collapsible section opened or closed, by its place.
    @MainActor
    static func report(log: Log) -> TemplateSectionReport {
        TemplateSectionReport(
            rowTapped: { position in
                SettingsTemplateEvents(log: log).rowTapped(position)
            },
            sectionToggled: { section, isExpanded in
                SettingsTemplateEvents(log: log).sectionToggled(section: section, isExpanded: isExpanded)
            }
        )
    }
}

/// What a settings template writes to the log, under "ui.settings-template": the entries every template writes, each
/// tap on a row by its place, each collapsible section opened or closed, and how many rows a search found. Never what
/// was typed.
struct SettingsTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.settings-template"

    let log: Log

    /// Events written to `log`, under the settings template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button or link in the row at `position`.
    func rowTapped(_ position: TemplateRowPosition) {
        log.info("rowTapped section=\(position.section) index=\(position.index)")
    }

    /// A person opened the collapsible section at `section`, where `isExpanded`, or closed it.
    func sectionToggled(section: Int, isExpanded: Bool) {
        log.info("sectionToggled section=\(section) isExpanded=\(isExpanded)")
    }

    /// A search found `resultCount` rows: as people start searching, and each time the count changes while they do.
    func searched(resultCount: Int) {
        log.debug("searched resultCount=\(resultCount)")
    }
}
