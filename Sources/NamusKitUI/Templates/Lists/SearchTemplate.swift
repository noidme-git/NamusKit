import NamusKitCore
import SwiftUI

/// A screen for searching: the system's search field, what to search for before people type, and what was found in
/// sections as they do.
///
/// The app searches: it watches `text`, waits for a pause in the typing as it sees fit, and passes the results in
/// `phase` and `results`, as SwiftUI `Section`s with their headers. The template shows where the search stands:
///
/// - Nothing typed: the app's `suggestions`, such as recent searches and suggested ones, each a
///   ``SearchSuggestionRow``, in sections under their headers.
/// - Typed, while `phase` is loading: placeholders where the results go.
/// - Results: the app's sections, each under its header, such as a ``SectionHeader`` with "See all"; while offline,
///   under a bar that says so, which stays while a new search runs or finds nothing, until results show that aren't
///   offline or people clear the search; failed, the app's `failure` content. The results are built as they come near
///   the screen, so a section of hundreds of them costs only the rows people see.
/// - No results, where `phase` is empty: the app's `noResults` content, such as an ``EmptyState``.
///
/// Given scopes, the search field has the system's scope bar, such as All, People and Groups, which sets `scope`.
/// Scrolling anything on the screen hides the keyboard: the suggestions, the results, or the no-results content.
///
/// The search field is the system's, unless the app gives the kit's own with ``searchField(_:)``, such as a
/// ``SearchField`` with a microphone and a camera inside it, which the system's can't hold. The kit's field is pinned
/// above the suggestions and results at every text size, so it keeps its place, and the focus in it, as the search
/// moves from step to step while people type.
///
/// ```swift
/// SearchTemplate(
///     text: $search.query,
///     scope: $search.scope,
///     scopes: SearchScope.allCases,
///     scopeTitle: { Text($0.title) },
///     phase: search.phase
/// ) {
///     ForEach(search.groups) { group in
///         Section {
///             ForEach(group.results.prefix(3)) { result in
///                 NavigationLink(value: result) { ResultRow(result) }
///             }
///         } header: {
///             SectionHeader(group.title, actionTitle: "See all") { search.showAll(group) }
///         }
///     }
/// } suggestions: {
///     Section("Recent") {
///         ForEach(search.recents.enumerated(), id: \.element.id) { index, recent in
///             SearchSuggestionRow(recent.text, kind: .recent, index: index, onDelete: { search.remove(recent) }) {
///                 search.run(recent)
///             }
///         }
///     }
/// } noResults: {
///     EmptyState("No results", systemImage: "magnifyingglass")
/// }
/// ```
///
/// A button or link in a result is drawn as its row: its label at the row's full width, taking taps all over, with
/// the theme's focus ring. VoiceOver reads the template as a container: the suggestions or the results, each section's
/// header as a heading, so the rotor moves from section to section, then its rows; a ``SectionHeader`` reads its
/// title alone as the heading, not its action. The template writes to the log under "ui.search-template": at notice
/// when it appears and goes, and as the results show offline or failed and come back, a new search keeping the phase
/// the last results showed until its own results show; at debug each step of the search, `idle`, `typing`, `results`
/// or `noResults`; at info a scope people chose, by its place among the scopes, and each result opened, by its
/// section's place and its own. Never what was typed, a scope's title or a result's words.
///
/// A button the app gives a style of its own keeps it, and its taps aren't written: give a result's button no style. A
/// kit row that's a button keeps its own style and writes its own tap, so the template doesn't write it again: a
/// ``PlaceRow``, a ``ThreadRow``, a ``CallRow`` or a ``NotificationRow`` under its own category, and a row of a
/// ``ChoiceGroup``, an ``OptionSearchList`` or a ``PeoplePicker`` under its list's.
///
/// - Made of: the template frame, `searchable` and `searchScopes` or the app's ``SearchField`` in their place,
///   `scrollDismissesKeyboard`, a scroll view of the app's sections, ``SkeletonBlock``s while results load, a
///   ``Banner`` in the bar style while offline, and the theme's background surface.
/// - Used by: an app's search screens: people, messages, products, places.
public struct SearchTemplate<
    Scope: Hashable & Sendable, Results: View, Suggestions: View, NoResults: View, Failure: View
>: View {
    private let text: Binding<String>
    private let prompt: Text?
    private let scope: Binding<Scope>?
    private let scopes: [Scope]
    private let scopeTitle: ((Scope) -> Text)?
    private let phase: ContentPhase
    private let results: Results
    private let suggestions: Suggestions
    private let noResults: NoResults
    private let failure: Failure
    /// The kit's search field, in place of the system's; nil for the system's.
    private var field: SearchField?

    /// Creates a search screen without scopes.
    ///
    /// - Parameters:
    ///   - text: What people typed in the search field.
    ///   - prompt: The words in the empty search field; the system's by default.
    ///   - phase: What the results are doing: loading while the app searches, loaded with what it found, empty where
    ///     it found nothing, failed. Loaded by default.
    ///   - results: The results, as `Section`s with their headers.
    ///   - suggestions: What shows before people type, such as recent searches. Nothing by default.
    ///   - noResults: What shows when a search finds nothing. Nothing by default.
    ///   - failure: What shows when a search failed. Nothing by default.
    public init(
        text: Binding<String>,
        prompt: Text? = nil,
        phase: ContentPhase = .loaded,
        @ViewBuilder results: () -> Results,
        @ViewBuilder suggestions: () -> Suggestions = { EmptyView() },
        @ViewBuilder noResults: () -> NoResults = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) where Scope == Never {
        self.text = text
        self.prompt = prompt
        scope = nil
        scopes = []
        scopeTitle = nil
        self.phase = phase
        self.results = results()
        self.suggestions = suggestions()
        self.noResults = noResults()
        self.failure = failure()
    }

    /// Creates a search screen with a scope bar.
    ///
    /// - Parameters:
    ///   - text: What people typed in the search field.
    ///   - scope: The scope the search is in, which the scope bar sets.
    ///   - scopes: The scopes, in the order the scope bar shows them.
    ///   - scopeTitle: Each scope's title in the scope bar.
    ///   - prompt: The words in the empty search field; the system's by default.
    ///   - phase: What the results are doing: loading while the app searches, loaded with what it found, empty where
    ///     it found nothing, failed. Loaded by default.
    ///   - results: The results, as `Section`s with their headers.
    ///   - suggestions: What shows before people type, such as recent searches. Nothing by default.
    ///   - noResults: What shows when a search finds nothing. Nothing by default.
    ///   - failure: What shows when a search failed. Nothing by default.
    public init(
        text: Binding<String>,
        scope: Binding<Scope>,
        scopes: [Scope],
        scopeTitle: @escaping (Scope) -> Text,
        prompt: Text? = nil,
        phase: ContentPhase = .loaded,
        @ViewBuilder results: () -> Results,
        @ViewBuilder suggestions: () -> Suggestions = { EmptyView() },
        @ViewBuilder noResults: () -> NoResults = { EmptyView() },
        @ViewBuilder failure: () -> Failure = { EmptyView() }
    ) {
        self.text = text
        self.prompt = prompt
        self.scope = scope
        self.scopes = scopes
        self.scopeTitle = scopeTitle
        self.phase = phase
        self.results = results()
        self.suggestions = suggestions()
        self.noResults = noResults()
        self.failure = failure()
    }

    /// The screen's phase as the last results left it, which a new search keeps until its own results show.
    @State private var keptPhase = ContentPhase.loaded

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The search screen.
    public var body: some View {
        let searchPhase = SearchTemplateLook.phase(query: text.wrappedValue, results: phase)
        let screenPhase = SearchTemplateLook.screenPhase(searchPhase, results: phase, kept: keptPhase)
        TemplateFrame(
            SearchTemplateEvents.self,
            phase: SearchTemplateLook.framePhase(searchPhase, results: phase),
            loggedPhase: screenPhase,
            refresh: nil,
            topBarScrolling: .never
        ) { arrangement in
            ScrollView {
                Group {
                    if searchPhase == .idle {
                        TemplateSectionList(sections: suggestions, style: .plain)
                    } else {
                        TemplateSectionList(
                            sections: results,
                            style: .plain,
                            report: SearchTemplateLook.report(log: log)
                        )
                    }
                }
                .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                .padding(.vertical, theme.spacing.large)
            }
        } placeholder: { arrangement in
            TemplateSectionsPlaceholder(style: .plain)
                .padding(.horizontal, arrangement.readableInset(in: arrangement.width))
                .padding(.vertical, theme.spacing.large)
        } empty: {
            noResults
        } failure: {
            failure
        } top: {
            if let field {
                field
            }
        } bottom: {
            EmptyView()
        }
        .scrollDismissesKeyboard(SearchTemplateLook.keyboardDismissal)
        .modifier(SearchTemplateSystemField(text: text, prompt: prompt, isShown: field == nil))
        .modifier(
            SearchTemplateScopes(
                scope: SearchTemplateLook.scopeChoice(scope, scopes: scopes, log: log),
                scopes: scopes,
                title: scopeTitle
            )
        )
        .onChange(of: searchPhase, initial: true) { _, searchPhase in
            SearchTemplateEvents(log: log).searchPhase(searchPhase)
        }
        .onChange(of: screenPhase, initial: true) { _, screenPhase in
            keptPhase = screenPhase
        }
    }
}

extension SearchTemplate where Scope == Never {
    /// This search screen with the kit's own `field` in place of the system's search field, such as a ``SearchField``
    /// with the app's microphone and camera inside it, which the system's field can't hold.
    ///
    /// The field is pinned above the suggestions and the results at every text size, at the screen's margins, so it
    /// keeps its place, and the focus in it, as the search moves from step to step while people type. Bind it to the
    /// same text as the template: the template's steps follow that text, as they do the system field's. A screen with
    /// the kit's field has no scope bar, which only the system's field shows.
    ///
    /// ```swift
    /// SearchTemplate(text: $query, phase: search.phase) {
    ///     results
    /// } suggestions: {
    ///     recents
    /// }
    /// .searchField(SearchField("Search products", text: $query, accessories: [microphone, camera]))
    /// ```
    ///
    /// - Parameter field: The kit's search field, bound to the template's text.
    public func searchField(_ field: SearchField) -> Self {
        var screen = self
        screen.field = field
        return screen
    }
}

/// The system's search field over the screen, where the template draws no field of the kit's in its place.
private struct SearchTemplateSystemField: ViewModifier {
    let text: Binding<String>
    let prompt: Text?
    let isShown: Bool

    func body(content: Content) -> some View {
        if isShown {
            content.searchable(text: text, prompt: prompt)
        } else {
            content
        }
    }
}

/// The system's scope bar under a search field, a title for each scope, where the template has scopes.
private struct SearchTemplateScopes<Scope: Hashable & Sendable>: ViewModifier {
    let scope: Binding<Scope>?
    let scopes: [Scope]
    let title: ((Scope) -> Text)?

    func body(content: Content) -> some View {
        if let scope, let title {
            content.searchScopes(scope) {
                ForEach(scopes, id: \.self) { scope in
                    title(scope)
                        .tag(scope)
                }
            }
        } else {
            content
        }
    }
}

/// Where a search stands, from what was typed and what the app's results are doing: a step of the search, beside the
/// results' own ``ContentPhase``.
enum SearchTemplatePhase: Hashable, Sendable, CaseIterable {
    /// Nothing typed: the suggestions show.
    case idle
    /// Typed, and the app is searching: placeholders show.
    case typing
    /// The app's results show, as they are: loaded, offline or failed.
    case results
    /// The search found nothing.
    case noResults
}

/// A search's rules: its step from what was typed and the results, what the frame shows and writes at each step, when
/// the keyboard goes, and what its results and scope bar write. Pure value code, apart from the log it's handed to
/// write to.
enum SearchTemplateLook {
    /// How the keyboard goes as people scroll anything on the screen: at once, as the scroll starts, since people
    /// who scroll what was found have finished typing.
    static let keyboardDismissal = ScrollDismissesKeyboardMode.immediately

    /// The step a search is at with `query` typed and the app's `results`: idle while nothing but spaces is typed,
    /// whatever the results; then typing while they load, no results where they're empty, and results otherwise.
    static func phase(query: String, results: ContentPhase) -> SearchTemplatePhase {
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .idle }
        switch results {
        case .loading: return .typing
        case .empty: return .noResults
        case .loaded, .offline, .failed: return .results
        }
    }

    /// What the frame draws at `phase` with the app's `results`: the suggestions, as loaded content, while idle;
    /// placeholders while typing; the results as they stand; and the no-results content as empty.
    static func framePhase(_ phase: SearchTemplatePhase, results: ContentPhase) -> ContentPhase {
        switch phase {
        case .idle: .loaded
        case .typing: .loading
        case .results: results
        case .noResults: .empty
        }
    }

    /// The screen's phase at `phase` with the app's `results`, given the one the last results left, `kept`: what the
    /// frame writes, which a search's own steps don't change, since `searchPhase` writes them at debug. Loaded while
    /// the suggestions show; where the results show, theirs: loaded, offline or failed; and while a search runs or
    /// where it found nothing, the one the last results left, so a search after results shown offline or failed
    /// writes nothing until its own results show.
    static func screenPhase(_ phase: SearchTemplatePhase, results: ContentPhase, kept: ContentPhase) -> ContentPhase {
        switch phase {
        case .idle: .loaded
        case .results: results
        case .typing, .noResults: kept
        }
    }

    /// What the results report: each result's button or link opened, written to `log` by its place.
    @MainActor
    static func report(log: Log) -> TemplateSectionReport {
        TemplateSectionReport(rowTapped: { position in
            SearchTemplateEvents(log: log).resultOpened(position)
        })
    }

    /// The binding the scope bar sets, where the search has a `scope`: it sets `scope`, and writes to `log` each scope
    /// people choose that differs from the current one, by its place in `scopes`. The app setting `scope` itself
    /// writes nothing. Nil without a scope.
    @MainActor
    static func scopeChoice<Scope: Hashable & Sendable>(
        _ scope: Binding<Scope>?,
        scopes: [Scope],
        log: Log
    ) -> Binding<Scope>? {
        scope.map { scope in
            Binding {
                scope.wrappedValue
            } set: { chosen in
                if chosen != scope.wrappedValue, let index = scopes.firstIndex(of: chosen) {
                    SearchTemplateEvents(log: log).scopeChosen(index: index)
                }
                scope.wrappedValue = chosen
            }
        }
    }
}

/// What a search template writes to the log, under "ui.search-template": the entries every template writes, each
/// step of the search, each scope people choose, and each result opened. Never what was typed.
struct SearchTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.search-template"

    let log: Log

    /// Events written to `log`, under the search template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The search moved to `phase`, or showed it as it appeared.
    func searchPhase(_ phase: SearchTemplatePhase) {
        log.debug("searchPhase phase=\(name: phase)")
    }

    /// A person chose the scope at `index` among the scopes, from 0.
    func scopeChosen(index: Int) {
        log.info("scopeChosen index=\(index)")
    }

    /// A person opened the result at `position`.
    func resultOpened(_ position: TemplateRowPosition) {
        log.info("resultOpened section=\(position.section) index=\(position.index)")
    }
}
