import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The search template's screen phase: what it writes at notice as searches run, show results, offline or failed, and
/// find nothing.
extension SearchTemplateTests {
    @Test("The frame writes the screen's phase: loaded idle, the results' own as they show, and what they left between")
    func screenPhase() {
        let offline = ContentPhase.offline(lastUpdated: nil)
        #expect(SearchTemplateLook.screenPhase(.idle, results: .failed, kept: offline) == .loaded)
        #expect(SearchTemplateLook.screenPhase(.results, results: .loaded, kept: offline) == .loaded)
        #expect(SearchTemplateLook.screenPhase(.results, results: offline, kept: .loaded) == offline)
        #expect(SearchTemplateLook.screenPhase(.results, results: .failed, kept: .loaded) == .failed)
        // A search running, or one that found nothing, leaves the phase the last results showed in.
        #expect(SearchTemplateLook.screenPhase(.typing, results: .loading, kept: .loaded) == .loaded)
        #expect(SearchTemplateLook.screenPhase(.typing, results: .loading, kept: offline) == offline)
        #expect(SearchTemplateLook.screenPhase(.noResults, results: .empty, kept: .failed) == .failed)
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

    @Test("Drawn, a new search after results shown offline or failed keeps their phase while it runs, writing nothing")
    func drawnNoticeOffline() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .notice)
        let typed = LogCoverageTests.appText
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
        stage.show(search(typed, .offline(lastUpdated: nil)))
        // Another search while offline: typing, then its results, offline again.
        stage.show(search("\(typed) more", .loading))
        stage.show(search("\(typed) more", .offline(lastUpdated: nil)))
        // One that found nothing keeps the phase too.
        stage.show(search("\(typed) else", .loading))
        stage.show(search("\(typed) else", .empty))
        stage.show(search(typed, .loading))
        stage.show(search(typed, .failed))
        // Another search that fails again.
        stage.show(search("\(typed) more", .loading))
        stage.show(search("\(typed) more", .failed))
        let written = sink.entries.filter { $0.category == SearchTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=offline"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=failed"),
            LogCoverageTests.Written(.warning, "failedShown")
        ])
    }

    @Test("Offline, the bar stays through a new search, its results and one that finds nothing: it shows once")
    func offlineBarStays() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .notice)
        let typed = LogCoverageTests.appText
        func search(_ query: String, _ results: ContentPhase) -> some View {
            SearchTemplate(text: .constant(query), phase: results) {
                Section {
                    Text(verbatim: LogCoverageTests.appText)
                }
            }
            .frame(width: 390, height: 640)
            .log(log)
        }
        let stage = Stage(search(typed, .offline(lastUpdated: nil)))
        // Another search while offline: typing, its results offline too, then one that finds nothing in what's kept.
        stage.show(search("\(typed) more", .loading))
        stage.show(search("\(typed) more", .offline(lastUpdated: nil)))
        stage.show(search("\(typed) else", .loading))
        stage.show(search("\(typed) else", .empty))
        let bar = sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
        #expect(bar == ["appeared tone=warning message=false actions=false closable=false announces=whenFirstShown"])
    }
}
