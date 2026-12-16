import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The search template: its phases from what was typed and how the results stand, what it draws and writes in each,
/// the scopes and opened results it writes, never what was typed, its headers read as headings, and its results
/// leading in both directions.
@MainActor
struct SearchTemplateTests {
    @Test(
        "The search is idle with nothing typed, typing while results load, then has results or none",
        arguments: [
            SearchCase(query: "", results: .loaded, phase: .idle),
            SearchCase(query: "", results: .loading, phase: .idle),
            SearchCase(query: "  ", results: .empty, phase: .idle),
            SearchCase(query: "shoes", results: .loading, phase: .typing),
            SearchCase(query: "shoes", results: .loaded, phase: .results),
            SearchCase(query: "shoes", results: .offline(lastUpdated: nil), phase: .results),
            SearchCase(query: "shoes", results: .failed, phase: .results),
            SearchCase(query: "shoes", results: .empty, phase: .noResults)
        ]
    )
    func phase(of search: SearchCase) {
        #expect(SearchTemplateLook.phase(query: search.query, results: search.results) == search.phase)
    }

    @Test("Idle shows the suggestions, typing the placeholders, then the results as they stand, or none as empty")
    func framePhase() {
        let offline = ContentPhase.offline(lastUpdated: Date(timeIntervalSince1970: 1_000))
        #expect(SearchTemplateLook.framePhase(.idle, results: .failed) == .loaded)
        #expect(SearchTemplateLook.framePhase(.typing, results: .loading) == .loading)
        #expect(SearchTemplateLook.framePhase(.results, results: .loaded) == .loaded)
        #expect(SearchTemplateLook.framePhase(.results, results: offline) == offline)
        #expect(SearchTemplateLook.framePhase(.results, results: .failed) == .failed)
        #expect(SearchTemplateLook.framePhase(.noResults, results: .empty) == .empty)
    }

    @Test("The frame writes the screen's phase: loaded through a search's steps, and the results' own as they show")
    func loggedPhase() {
        let offline = ContentPhase.offline(lastUpdated: nil)
        #expect(SearchTemplateLook.loggedPhase(.idle, results: .failed) == .loaded)
        #expect(SearchTemplateLook.loggedPhase(.typing, results: .loading) == .loaded)
        #expect(SearchTemplateLook.loggedPhase(.noResults, results: .empty) == .loaded)
        #expect(SearchTemplateLook.loggedPhase(.results, results: .loaded) == .loaded)
        #expect(SearchTemplateLook.loggedPhase(.results, results: offline) == offline)
        #expect(SearchTemplateLook.loggedPhase(.results, results: .failed) == .failed)
    }

    @Test("Drawn, a search's steps write no phase at notice; results shown failed, and back, do")
    func drawnNotice() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .notice)
        func search(_ query: String, _ results: ContentPhase) -> some View {
            SearchTemplate(text: .constant(query), phase: results) {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(search("", .loaded))
        stage.show(search(LogCoverageTests.appText, .loading))
        stage.show(search(LogCoverageTests.appText, .loaded))
        stage.show(search(LogCoverageTests.appText, .empty))
        stage.show(search(LogCoverageTests.appText, .failed))
        stage.show(search(LogCoverageTests.appText, .loaded))
        let written = sink.entries.filter { $0.category == SearchTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=failed"),
            LogCoverageTests.Written(.warning, "failedShown"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=loaded")
        ])
    }

    @Test("A search drawn under a log writes each phase it moves to at debug, and never what was typed")
    func drawnPhases() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        func search(_ query: String, _ results: ContentPhase) -> some View {
            SearchTemplate(text: .constant(query), phase: results) {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
            } suggestions: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(search("", .loaded))
        stage.show(search(LogCoverageTests.appText, .loading))
        // More typed while the results load: still typing.
        stage.show(search("\(LogCoverageTests.appText) more", .loading))
        stage.show(search(LogCoverageTests.appText, .loaded))
        stage.show(search(LogCoverageTests.appText, .empty))
        let phases = sink.entries.filter { $0.category == SearchTemplateEvents.category && $0.level == .debug }
        #expect(phases.map(\.message) == [
            "searchPhase phase=idle", "searchPhase phase=typing", "searchPhase phase=results",
            "searchPhase phase=noResults"
        ])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Idle, the suggestions show and not the results; with results, the results and not the suggestions")
    func showsWhatTheSearchIsAt() throws {
        func shows(_ query: String) throws -> (suggestions: Bool, results: Bool) {
            let search = SearchTemplate(text: .constant(query)) {
                Section {
                    Rectangle().fill(Color(ComponentDirection.blue)).frame(height: 24)
                }
            } suggestions: {
                Rectangle().fill(Color(ComponentDirection.red)).frame(height: 24)
            }
            .frame(width: 390, height: 640)
            let pixels = try ComponentDirection.draw(search, in: .solid, direction: .leftToRight)
            return (
                pixels.centreColumn(of: ComponentDirection.red) != nil,
                pixels.centreColumn(of: ComponentDirection.blue) != nil
            )
        }
        let idle = try shows("")
        #expect(idle.suggestions && !idle.results)
        let found = try shows("shoes")
        #expect(!found.suggestions && found.results)
    }

    @Test("A scope people choose is written by its place; choosing it again, or the app setting it, writes nothing")
    func scopeChosen() throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let state = ScopeState()
        let choice = try #require(SearchTemplateLook.scopeChoice(
            state.binding,
            scopes: [SearchScopeSample.all, .people, .products],
            log: log
        ))
        choice.wrappedValue = .products
        #expect(state.scope == .products)
        #expect(choice.wrappedValue == .products)
        choice.wrappedValue = .products
        state.scope = .people
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "scopeChosen index=2")
        ])
        #expect(sink.entries.map(\.category) == [SearchTemplateEvents.category])
        // A search without scopes has no scope bar to choose with.
        #expect(SearchTemplateLook.scopeChoice(Binding<SearchScopeSample>?.none, scopes: [], log: log) == nil)
    }

    @Test("A result's button opened is written at info by its section and its place in it")
    func resultOpened() throws {
        let sink = InMemoryLogSink()
        let report = SearchTemplateLook.report(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let rowTapped = try #require(report.rowTapped)
        rowTapped(TemplateRowPosition(section: 1, index: 0))
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "resultOpened section=1 index=0")
        ])
        #expect(sink.entries.map(\.category) == [SearchTemplateEvents.category])
        // A search writes no section coming into view.
        #expect(report.sectionVisibility == nil)
    }

    @Test("Drawn, a result's button is drawn as its row, and opening it is written by its place, never its words")
    func resultOpenedDrawn() throws {
        let sink = InMemoryLogSink()
        let kept = KeptRowTaps()
        func search() -> some View {
            SearchTemplate(text: .constant(LogCoverageTests.appText)) {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
                Section {
                    Button {} label: { Text(verbatim: LogCoverageTests.appText) }
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .info))
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(search())
        stage.show(search())
        let tapped = try #require(kept.handles.first?.tap.tapped)
        tapped()
        let written = sink.entries.filter { $0.category == SearchTemplateEvents.category && $0.level == .info }
        #expect(written.map(\.message) == ["resultOpened section=1 index=0"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("The suggestions' headers and the results' are read as headings", arguments: ["", "shoes"])
    func headersAreHeadings(query: String) {
        let applied = AppliedAccessibilityReading.values(
            in: SearchTemplate(text: .constant(query)) {
                Section {
                    Text(verbatim: "Trail shoes")
                } header: {
                    Text(verbatim: "Products")
                }
            } suggestions: {
                Section {
                    Text(verbatim: "shoes")
                } header: {
                    Text(verbatim: "Recent")
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(TemplateSectionsLook.heading))
    }

    // SwiftUI's scroll views take the mode from the environment and give their content the default, so no view the
    // app puts in a search can read it, on any platform: the rule is checked here, and its use in the code.
    @Test("Scrolling the screen hides the keyboard at once, as the scroll starts")
    func keyboardHidesOnScroll() {
        #expect(SearchTemplateLook.keyboardDismissal == .immediately)
    }

    @Test(
        "A section of results starts at the leading side: the left, or the right right to left",
        arguments: ComponentDirection.directions
    )
    func resultsLead(direction: LayoutDirection) throws {
        let search = SearchTemplate(text: .constant("shoes")) {
            Section {
                Rectangle().fill(Color(ComponentDirection.blue)).frame(height: 24)
            } header: {
                ComponentDirection.probe(ComponentDirection.red)
            }
        }
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: search,
            family: .solid,
            direction: direction
        )
    }
}

/// What was typed and how the results stand, and the search's phase they make.
struct SearchCase: Sendable {
    let query: String
    let results: ContentPhase
    let phase: SearchTemplatePhase
}

/// The scopes of the test's search.
enum SearchScopeSample: Hashable, CaseIterable {
    case all, people, products
}

/// Where a test keeps its search's scope, as an app's state would.
@MainActor
private final class ScopeState {
    var scope = SearchScopeSample.all

    /// A binding to the scope, as an app's state gives one.
    var binding: Binding<SearchScopeSample> {
        Binding(get: { self.scope }, set: { self.scope = $0 })
    }
}
