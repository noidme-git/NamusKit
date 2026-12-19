import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The settings template: a tap on a row's button written by its place, a search written by how many rows it found and
/// never by what was typed, the app's phase written whatever a search finds, the header kept out of a search, and its
/// sections leading in both directions.
@MainActor
struct SettingsTemplateTests {
    @Test("A tap on a row's button is written at info by its section and its place in it, never by its words")
    func rowTapped() throws {
        let sink = InMemoryLogSink()
        let report = SettingsTemplateLook.report(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let rowTapped = try #require(report.rowTapped)
        var opened = false
        TemplateSectionsLook.run(
            tapped: { rowTapped(TemplateRowPosition(section: 1, index: 2)) },
            action: { opened = true }
        )
        #expect(opened)
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.info, "rowTapped section=1 index=2")
        ])
        #expect(sink.entries.map(\.category) == [SettingsTemplateEvents.category])
        // Settings write no section coming into view.
        #expect(report.sectionVisibility == nil)
    }

    @Test("Drawn, a button in a row is drawn as the row, and its tap is written by the row's place, never its words")
    func rowButtonIsTheRow() throws {
        let sink = InMemoryLogSink()
        let kept = KeptRowTaps()
        func settings() -> some View {
            SettingsTemplate {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                    Button {} label: { Text(verbatim: LogCoverageTests.appText) }
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .info))
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(settings())
        stage.show(settings())
        let tapped = try #require(kept.handles.first?.tap.tapped)
        tapped()
        let written = sink.entries.filter { $0.category == SettingsTemplateEvents.category && $0.level == .info }
        #expect(written.map(\.message) == ["rowTapped section=1 index=1"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
        // The button's row is drawn as the row; the rows of words aren't buttons.
        let applied = AppliedAccessibilityReading.values(in: settings())
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count == 1)
    }

    @Test("A kit row that's a button, such as a place row, keeps its own tap, which the template doesn't write again")
    func kitRowWritesItsOwnTap() throws {
        let sink = InMemoryLogSink()
        let kept = KeptRowTaps()
        func settings() -> some View {
            SettingsTemplate {
                Section {
                    PlaceRow(LogCoverageTests.appText, index: 0) {}
                    Button {} label: { Text(verbatim: LogCoverageTests.appText) }
                }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .info))
            .overlayPreferenceValue(TemplateRowTaps.self) { handles in
                kept.keep(handles)
            }
        }
        let stage = Stage(settings())
        stage.show(settings())
        // Only the plain button, the second row, hands its tap up to its row: the place row writes its own.
        #expect(kept.handles.count == 1)
        let tapped = try #require(kept.handles.first?.tap.tapped)
        tapped()
        let written = sink.entries.filter { $0.category == SettingsTemplateEvents.category && $0.level == .info }
        #expect(written.map(\.message) == ["rowTapped section=0 index=1"])
    }

    @Test("A search writes how many rows it found as it starts and as that changes, and never what was typed")
    func searched() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        func settings(query: String, rows: Int) -> some View {
            SettingsTemplate(searchText: .constant(query)) {
                Section {
                    ForEach(0..<rows, id: \.self) { row in
                        Text(verbatim: "\(LogCoverageTests.appText) \(row)")
                    }
                } header: {
                    Text(verbatim: LogCoverageTests.appText)
                }
            } header: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(settings(query: "", rows: 5))
        stage.show(settings(query: LogCoverageTests.appText, rows: 2))
        // More typed, the same rows: nothing new to write.
        stage.show(settings(query: "\(LogCoverageTests.appText) more", rows: 2))
        stage.show(settings(query: LogCoverageTests.appText, rows: 3))
        // The search cleared: every row is back, and no search is written.
        stage.show(settings(query: "", rows: 5))
        let searches = sink.entries.filter { $0.category == SettingsTemplateEvents.category && $0.level == .debug }
        #expect(searches.map(\.message) == ["searched resultCount=2", "searched resultCount=3"])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Drawn, a search that finds nothing writes no phase: the app's settings are still loaded; the app's own do")
    func nothingFoundWritesNoPhase() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .notice)
        func settings(query: String, rows: Int, phase: ContentPhase = .loaded) -> some View {
            SettingsTemplate(searchText: .constant(query), phase: phase) {
                Section {
                    ForEach(0..<rows, id: \.self) { row in
                        Text(verbatim: "\(LogCoverageTests.appText) \(row)")
                    }
                }
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(settings(query: LogCoverageTests.appText, rows: 0))
        stage.show(settings(query: "", rows: 2))
        stage.show(settings(query: LogCoverageTests.appText, rows: 0))
        stage.show(settings(query: LogCoverageTests.appText, rows: 0, phase: .failed))
        let written = sink.entries.filter { $0.category == SettingsTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=failed"),
            LogCoverageTests.Written(.warning, "failedShown")
        ])
    }

    @Test("A settings page opened on a search writes it as it appears")
    func searchedAtFirst() {
        let sink = InMemoryLogSink()
        _ = Stage(
            SettingsTemplate(searchText: .constant("wi")) {
                Section { Text(verbatim: "Wi-Fi") }
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        let searches = sink.entries.filter { $0.category == SettingsTemplateEvents.category && $0.level == .debug }
        #expect(searches.map(\.message) == ["searched resultCount=1"])
    }

    @Test("A search is anything typed but spaces; a page without a search field never searches")
    func isSearching() {
        #expect(!SettingsTemplateLook.isSearching(nil))
        #expect(!SettingsTemplateLook.isSearching(""))
        #expect(!SettingsTemplateLook.isSearching("  "))
        #expect(SettingsTemplateLook.isSearching("wi"))
    }

    @Test("A search of loaded settings that finds no rows shows the app's empty content; otherwise the app's phase")
    func nothingFound() {
        let none = SettingsTemplateSearch(isSearching: true, rowCount: 0)
        #expect(SettingsTemplateLook.framePhase(.loaded, search: none) == .empty)
        #expect(SettingsTemplateLook.framePhase(.offline(lastUpdated: nil), search: none) == .empty)
        #expect(SettingsTemplateLook.framePhase(.loading, search: none) == .loading)
        #expect(SettingsTemplateLook.framePhase(.failed, search: none) == .failed)
        let notSearching = SettingsTemplateSearch(isSearching: false, rowCount: 0)
        #expect(SettingsTemplateLook.framePhase(.loaded, search: notSearching) == .loaded)
        let found = SettingsTemplateSearch(isSearching: true, rowCount: 2)
        #expect(SettingsTemplateLook.framePhase(.loaded, search: found) == .loaded)
    }

    @Test("Drawn, a search that finds nothing shows the app's empty content in place of the sections")
    func emptyShows() throws {
        let settings = SettingsTemplate(searchText: .constant("zz")) {
            Section {
                EmptyView()
            }
        } empty: {
            Rectangle().fill(Color(ComponentDirection.red)).frame(width: 48, height: 48)
        }
        .frame(width: 390, height: 640)
        let pixels = try ComponentDirection.draw(settings, in: .solid, direction: .leftToRight)
        #expect(pixels.centreColumn(of: ComponentDirection.red) != nil)
    }

    @Test("While people search, the header goes, so only the rows the app found show")
    func headerLeavesASearch() throws {
        func showsHeader(query: String) throws -> Bool {
            let settings = SettingsTemplate(searchText: .constant(query)) {
                Section { Text(verbatim: "Wi-Fi") }
            } header: {
                Rectangle().fill(Color(ComponentDirection.red)).frame(height: 24)
            }
            .frame(width: 390, height: 640)
            let pixels = try ComponentDirection.draw(settings, in: .solid, direction: .leftToRight)
            return pixels.centreColumn(of: ComponentDirection.red) != nil
        }
        #expect(try showsHeader(query: ""))
        #expect(try !showsHeader(query: "wi"))
    }

    @Test(
        "A section's header sits at the leading side: the left, or the right right to left",
        arguments: ComponentDirection.directions
    )
    func headersLead(direction: LayoutDirection) throws {
        let settings = SettingsTemplate {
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
            in: settings,
            family: .solid,
            direction: direction
        )
    }

    @Test("Each section's header is read as a heading")
    func headersAreHeadings() {
        let applied = AppliedAccessibilityReading.values(
            in: SettingsTemplate {
                Section {
                    Text(verbatim: "Wi-Fi")
                } header: {
                    Text(verbatim: "Network")
                }
            }
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(TemplateSectionsLook.heading))
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
