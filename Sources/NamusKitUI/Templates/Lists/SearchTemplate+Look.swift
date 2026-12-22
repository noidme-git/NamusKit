import NamusKitCore
import SwiftUI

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
