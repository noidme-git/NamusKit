import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What every template shares through the frame: the phase and what the log may say of it, the arrangement each width
/// and text size gives, the requests for more, the shared entries, the offline bar, and what VoiceOver gets.
@MainActor
struct TemplateFrameTests {
    @Test("A phase's kind leaves out an offline phase's date, and only loaded and offline show the app's content")
    func phaseKinds() {
        let phases: [ContentPhase] = [.loading, .loaded, .empty, .failed, .offline(lastUpdated: nil)]
        #expect(phases.map(\.kind) == [.loading, .loaded, .empty, .failed, .offline])
        #expect(ContentPhase.offline(lastUpdated: Date(timeIntervalSince1970: 1_000)).kind == .offline)
        #expect(phases.map(\.showsContent) == [false, true, false, false, true])
        #expect(ContentPhase.offline(lastUpdated: nil) != .offline(lastUpdated: Date(timeIntervalSince1970: 0)))
    }

    @Test("A phone held upright lays out one column at the compact margins, and a grid of two")
    func compact() {
        let arrangement = Self.arrangement(width: 390, sizeClass: .compact)
        #expect(arrangement.widthClass == .compact)
        #expect(arrangement.margin == 16)
        #expect(arrangement.gutter == 12)
        #expect(!arrangement.showsSideColumn)
        #expect(arrangement.mainColumnWidth == 390)
        #expect(arrangement.gridColumns == 2)
        #expect(arrangement.readableInset(in: 390) == 16)
    }

    @Test("A wide screen puts the side column beside the main one, whose words keep the readable width in the middle")
    func regular() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular)
        #expect(arrangement.widthClass == .regular)
        #expect(arrangement.margin == 24)
        #expect(arrangement.showsSideColumn)
        #expect(arrangement.sideColumnWidth == 320)
        // 1,180 less the 320-point side column and the 24-point margin beyond it.
        #expect(arrangement.mainColumnWidth == 836)
        #expect(arrangement.readableInset(in: arrangement.mainColumnWidth) == 82)
        #expect(arrangement.gridColumns == 5)
        // A template with nothing for a side column keeps the whole width, its words still at the readable width.
        let alone = Self.arrangement(width: 1_180, sizeClass: .regular, hasSideColumn: false)
        #expect(!alone.showsSideColumn)
        #expect(alone.mainColumnWidth == 1_180)
        #expect(alone.readableInset(in: 1_180) == 254)
    }

    @Test("At accessibility text sizes everything lays out in one column, a grid's too, at any width")
    func stacked() {
        let arrangement = Self.arrangement(width: 1_180, sizeClass: .regular, stacksContent: true)
        #expect(!arrangement.showsSideColumn)
        #expect(arrangement.mainColumnWidth == 1_180)
        #expect(arrangement.gridColumns == 1)
    }

    @Test("A side column shows only where the main column keeps its least width, never where the system says compact")
    func sideColumnRoom() {
        var layout = Theme.Layout.standard
        layout.sideColumnWidth = 420
        // 700 - 48 - 16 - 420 = 216 fits a 180-point column; 640 leaves 156, which doesn't.
        #expect(Self.arrangement(width: 700, sizeClass: nil, layout: layout).showsSideColumn)
        #expect(!Self.arrangement(width: 640, sizeClass: nil, layout: layout).showsSideColumn)
        #expect(!Self.arrangement(width: 852, sizeClass: .compact).showsSideColumn)
    }

    @Test("A template asks for more once at each count of items it reaches, numbering its requests from 1")
    func paging() {
        var paging = TemplatePaging()
        #expect(paging.request(at: 20) == 1)
        #expect(paging.request(at: 20) == nil)
        #expect(paging.request(at: 40) == 2)
        #expect(paging.request(at: 40) == nil)
        #expect(paging.request(at: 20) == 3)
        #expect(paging.requests == 3)
    }

    @Test("Every template writes its phase as it appears and changes, a warning for a failure, a pull and each request")
    func sharedEntries() {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        events.appeared(.loading)
        events.changed(.failed)
        events.changed(.offline)
        events.refreshPulled()
        events.loadMoreRequested(request: 2)
        events.disappeared()
        #expect(sink.entries.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loading"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=failed"),
            LogCoverageTests.Written(.warning, "failedShown"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=offline"),
            LogCoverageTests.Written(.info, "refreshPulled"),
            LogCoverageTests.Written(.debug, "loadMoreRequested request=2"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
        #expect(Set(sink.entries.map(\.category)) == [ListTemplateEvents.category])
    }

    @Test("A template drawn under a log writes the phase it appears in, each phase the app changes it to, and going")
    func drawnPhases() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .info)
        func list(_ phase: ContentPhase, isShown: Bool = true) -> some View {
            Shown(isShown: isShown) {
                ListTemplate(phase: phase) {
                    Text(verbatim: LogCoverageTests.appText)
                }
                .frame(width: 390, height: 640)
            }
            .log(log)
        }
        let stage = Stage(list(.loading))
        stage.show(list(.failed))
        stage.show(list(.offline(lastUpdated: Date(timeIntervalSince1970: 1_000))))
        // A new date while offline is the same phase.
        stage.show(list(.offline(lastUpdated: Date(timeIntervalSince1970: 2_000))))
        stage.show(list(.loaded, isShown: false))
        let written = sink.entries.filter { $0.category == ListTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loading"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=failed"),
            LogCoverageTests.Written(.warning, "failedShown"),
            LogCoverageTests.Written(.notice, "phaseChanged phase=offline"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
        #expect(!sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Offline, the template shows a bar in the warning tone saying so, with how long ago only given a date")
    func offlineBar() {
        func banners(_ phase: ContentPhase) -> [String] {
            let sink = InMemoryLogSink()
            _ = Stage(
                ListTemplate(phase: phase) { Text(verbatim: LogCoverageTests.appText) }
                    .frame(width: 390, height: 640)
                    .log(Log(category: "app", sink: sink, minimumLevel: .notice))
            )
            return sink.entries.filter { $0.category == BannerEvents.category }.map(\.message)
        }
        #expect(banners(.offline(lastUpdated: Date(timeIntervalSince1970: 1_000))) == [
            "appeared tone=warning message=true actions=false closable=false announces=whenFirstShown",
            "disappeared"
        ])
        #expect(banners(.offline(lastUpdated: nil)) == [
            "appeared tone=warning message=false actions=false closable=false announces=whenFirstShown",
            "disappeared"
        ])
        #expect(banners(.loaded).isEmpty)
        #expect(banners(.failed).isEmpty)
    }

    @Test("The offline bar's words are the kit's, keyed to the frame")
    func offlineWords() {
        #expect(TemplateFrameLook.offlineTitle.key == "template-frame.offline")
        #expect(String(localized: TemplateFrameLook.offlineTitle.withLocale("en")) == "You're offline")
    }

    @Test("Without bars the content takes the whole screen, from its top to its foot")
    func contentFillsWithoutBars() throws {
        let frame = TemplateFrame(ListTemplateEvents.self, phase: .loaded, refresh: nil, hasSideColumn: false) { _ in
            Color(ComponentDirection.red)
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            EmptyView()
        } bottom: {
            EmptyView()
        }
        let rows = try Self.contentRows(of: frame)
        #expect(rows == Self.screen.rows.lowerBound...Self.screen.rows.upperBound - 1)
    }

    @Test("The bars take their room from the content: it starts under the top bar and ends over the bottom one")
    func contentFitsBetweenBars() throws {
        let frame = TemplateFrame(ListTemplateEvents.self, phase: .loaded, refresh: nil, hasSideColumn: false) { _ in
            Color(ComponentDirection.red)
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            Text(verbatim: "Filters")
        } bottom: {
            Text(verbatim: "Total")
        }
        let rows = try #require(try Self.contentRows(of: frame))
        #expect(rows.lowerBound > Self.screen.rows.lowerBound)
        #expect(rows.upperBound < Self.screen.rows.upperBound - 1)
        try ComponentDirection.expectDraws(frame, width: 390, height: 844, family: .solid, direction: .leftToRight)
    }

    @Test("VoiceOver reads a template as a container of its parts, and each column as one")
    func readsAsAContainer() {
        let applied = AppliedAccessibilityReading.values(
            in: ListTemplate { Text(verbatim: "Row") }.frame(width: 390, height: 640)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(TemplateFrameLook.frame.element == .container)
        #expect(TemplateFrameLook.column.element == .container)
        #expect(!TemplateFrameLook.frame.isHidden)
    }

    /// A phone's screen, in pixels, where ``ComponentDirection/draw(_:in:direction:)`` draws a view of its size.
    private static let screen = PixelFrame(left: 8, top: 8, width: 390, height: 844).scaled(by: 2)

    /// The first and last rows, in pixels, where the content's red shows down the middle of `frame` on a phone's
    /// screen; nil where it doesn't show.
    private static func contentRows(of frame: some View) throws -> ClosedRange<Int>? {
        let pixels = try ComponentDirection.draw(
            frame.frame(width: 390, height: 844),
            in: .solid,
            direction: .leftToRight
        )
        let rows = (0..<pixels.height).filter { row in
            pixels.shows(ComponentDirection.red, column: pixels.width / 2, row: row)
        }
        guard let first = rows.first, let last = rows.last else { return nil }
        return first...last
    }

    /// The arrangement at `width` with the standard layout, unless given another.
    private static func arrangement(
        width: CGFloat,
        sizeClass: UserInterfaceSizeClass?,
        layout: Theme.Layout = .standard,
        stacksContent: Bool = false,
        hasSideColumn: Bool = true
    ) -> TemplateArrangement {
        TemplateArrangement(
            width: width,
            sizeClass: sizeClass,
            layout: layout,
            stacksContent: stacksContent,
            hasSideColumn: hasSideColumn
        )
    }
}

extension LocalizedStringResource {
    /// This resource in the locale `identifier`.
    fileprivate func withLocale(_ identifier: String) -> LocalizedStringResource {
        var resource = self
        resource.locale = Locale(identifier: identifier)
        return resource
    }
}
