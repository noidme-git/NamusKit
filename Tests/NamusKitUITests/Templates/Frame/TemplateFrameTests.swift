import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What every template shares through the frame and the screen it draws on: the phase and what the log may say of it,
/// the requests for more, a pull to refresh, the shared entries, the offline bar, the bars' room, and what VoiceOver
/// gets.
@MainActor
struct TemplateFrameTests {
    @Test("A phase's kind leaves out an offline phase's date")
    func phaseKinds() {
        let phases: [ContentPhase] = [.loading, .loaded, .empty, .failed, .offline(lastUpdated: nil)]
        #expect(phases.map(\.kind) == [.loading, .loaded, .empty, .failed, .offline])
        #expect(ContentPhase.offline(lastUpdated: Date(timeIntervalSince1970: 1_000)).kind == .offline)
        #expect(ContentPhase.offline(lastUpdated: nil) != .offline(lastUpdated: Date(timeIntervalSince1970: 0)))
    }

    @Test("The end coming into view asks for more, numbered from 1, never while a request runs, and again once it ends")
    func pager() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let gate = LoadGate()
        let pager = TemplatePager()
        let first = pager.endAppeared(loadMore: { await gate.load() }, events: events)
        #expect(first != nil)
        #expect(pager.isRequesting)
        // The end comes into view again while the request runs: nothing more.
        #expect(pager.endAppeared(loadMore: { await gate.load() }, events: events) == nil)
        gate.open()
        await first?.value
        #expect(!pager.isRequesting)
        // The request brought nothing, so the same count: the end coming into view asks again.
        _ = await pager.endAppeared(loadMore: { await gate.load() }, events: events)?.value
        #expect(pager.requests == 2)
        #expect(gate.started == 2)
        #expect(gate.cancelled == 0)
        #expect(sink.entries.map(\.message) == ["loadMoreRequested request=1", "loadMoreRequested request=2"])
    }

    @Test("A pull to refresh writes the pull before the app's refresh runs, which it waits on")
    func pull() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        var order: [String] = []
        await TemplateRefresh<ListTemplateEvents>.pull({
            order.append(sink.entries.map(\.message).joined())
        }, events: events)
        #expect(order == ["refreshPulled"])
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
        let frame = TemplateFrame(ListTemplateEvents.self, phase: .loaded, refresh: nil) { _ in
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
        let frame = TemplateFrame(ListTemplateEvents.self, phase: .loaded, refresh: nil) { _ in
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

    @Test("A top bar the template fills with nothing, as an `if` that's false, takes no room from the content")
    func emptyTopBar() throws {
        let showsFilters = false
        let frame = TemplateFrame(ListTemplateEvents.self, phase: .loaded, refresh: nil) { _ in
            Color(ComponentDirection.red)
        } placeholder: { _ in
            EmptyView()
        } empty: {
            EmptyView()
        } failure: {
            EmptyView()
        } top: { _ in
            if showsFilters {
                Text(verbatim: "Filters")
            }
        } bottom: {
            EmptyView()
        }
        let rows = try Self.contentRows(of: frame)
        #expect(rows == Self.screen.rows.lowerBound...Self.screen.rows.upperBound - 1)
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

    /// Every template was drawn in the frame, so the skeleton's and the banners' lines named as their users the
    /// templates that always draw their content, which never show a placeholder or the offline bar.
    @Test("A template that always draws its content is drawn on the screen alone: it reaches no placeholder or banner")
    func alwaysLoadedReachNoPhase() throws {
        let components = Set(try DocumentationTests.components().map(\.name))
        let uses = ComponentUses(files: try KitSources.files(withExtension: "swift"), components: components)
        #expect(uses.users["skeleton"]?.contains("ListTemplate") == true, "a template whose content loads does")
        for part in ["skeleton", "Banner", "bannerStyle", "bannerAnnounces"] {
            let reaching = (uses.users[part] ?? []).intersection(Self.alwaysLoaded)
            #expect(reaching.isEmpty, "\(part): \(reaching.sorted())")
        }
    }

    /// The templates that always draw their content: none has a phase.
    private static let alwaysLoaded: Set<String> = [
        "CallTemplate", "LockTemplate", "MediaSendTemplate", "OnboardingTemplate", "OutcomeTemplate",
        "PlacePickerTemplate", "ShareCodeTemplate", "SignInTemplate", "StepFlowTemplate"
    ]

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
}

extension LocalizedStringResource {
    /// This resource in the locale `identifier`.
    fileprivate func withLocale(_ identifier: String) -> LocalizedStringResource {
        var resource = self
        resource.locale = Locale(identifier: identifier)
        return resource
    }
}
