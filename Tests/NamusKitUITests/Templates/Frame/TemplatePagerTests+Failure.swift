import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI
#if os(macOS)
import AppKit
#endif

/// A template's pager when the app's request for more fails: it stops asking, Try Again takes the spinner's place and
/// asks at once, content that grows takes the failure away, and the app's end row shows once there's no more.
extension TemplatePagerTests {
    /// A request that fails as a network would.
    struct Offline: Error {}

    /// The app's request for more, failing its first `failures` times.
    static func load(failing failures: Int, attempts: HeldValue<Int>) -> @MainActor () async throws -> Void {
        {
            attempts.value += 1
            if attempts.value <= failures {
                throw Offline()
            }
        }
    }

    @Test("A request that throws stops the paging, written at warning with its number: the end asks nothing more")
    func failureStops() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let attempts = HeldValue(0)
        let load = Self.load(failing: 5, attempts: attempts)
        let pager = TemplatePager()
        await pager.endAppeared(count: 4, loadMore: load, events: events)?.value
        #expect(pager.failedRequest == 1)
        #expect(!pager.isRequesting)
        pager.endDisappeared()
        #expect(pager.endAppeared(count: 4, loadMore: load, events: events) == nil, "never a loop of failures")
        #expect(pager.countChanged(to: 3, loadMore: load, events: events) == nil, "nor as a card goes")
        #expect(pager.failedRequest == 1, "a card that goes isn't what failed coming")
        #expect(attempts.value == 1)
        let messages = sink.entries.map(\.message)
        #expect(messages.first == "loadMoreRequested request=1")
        #expect(messages.last?.hasPrefix("pageFailed request=1 error=") == true, "\(messages)")
        #expect(sink.entries.last?.level == .warning)
    }

    @Test("A row the app takes away as a request starts and puts back as it fails brings no other request")
    func rowBackAfterFailure() async {
        let events = ListTemplateEvents(log: .disabled)
        let pager = TemplatePager()
        let attempts = HeldValue(0)
        let load: @MainActor () async throws -> Void = {
            attempts.value += 1
            // The app takes a row of its own away as the request starts: 39 drawn while it runs.
            pager.countChanged(to: 39, loadMore: {}, events: events)
            throw Offline()
        }
        await pager.endAppeared(count: 40, loadMore: load, events: events)?.value
        #expect(pager.failedRequest == 1)
        // It puts the row back as the request fails: as many as the grid held as the request began, no more.
        #expect(pager.countChanged(to: 40, loadMore: load, events: events) == nil, "never a loop of failures")
        #expect(pager.failedRequest == 1, "Try Again stays")
        #expect(attempts.value == 1)
    }

    @Test("Try Again is written at info and asks again at once; a request that ends takes the failure away")
    func retry() async {
        let sink = InMemoryLogSink()
        let events = ListTemplateEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let attempts = HeldValue(0)
        let load = Self.load(failing: 1, attempts: attempts)
        let pager = TemplatePager()
        #expect(pager.retry(loadMore: load, events: events) == nil, "Try Again only after a failure")
        await pager.endAppeared(count: 4, loadMore: load, events: events)?.value
        #expect(pager.failedRequest == 1)
        await pager.retry(loadMore: load, events: events)?.value
        #expect(pager.failedRequest == nil)
        #expect(attempts.value == 2)
        #expect(Array(sink.entries.map(\.message).suffix(2)) == ["retried", "loadMoreRequested request=2"])
        #expect(sink.entries.first { $0.message == "retried" }?.level == .info)
    }

    @Test("A request cancelled is no failure: the pager asks again as before")
    func cancelledIsNoFailure() async {
        let pager = TemplatePager()
        let events = ListTemplateEvents(log: .disabled)
        await pager.endAppeared(count: 2, loadMore: { throw CancellationError() }, events: events)?.value
        #expect(pager.failedRequest == nil)
        pager.endDisappeared()
        await pager.endAppeared(count: 2, loadMore: {}, events: events)?.value
        #expect(pager.requests == 2)
    }

    @Test("Content that grows after a failure, as a refresh that brings more does, takes it away and asks as before")
    func growthTakesFailureAway() async {
        let pager = TemplatePager()
        let events = ListTemplateEvents(log: .disabled)
        await pager.endAppeared(count: 4, loadMore: { throw Offline() }, events: events)?.value
        #expect(pager.failedRequest == 1)
        // Six cards now, the end still in view: more than the grid held as the request failed.
        await pager.countChanged(to: 6, loadMore: {}, events: events)?.value
        #expect(pager.failedRequest == nil)
        #expect(pager.requests == 2)
    }

    @Test("Drawn, a grid whose request fails shows Try Again in the spinner's place, announced once, which asks again")
    func gridFailure() async throws {
        let heard = HeardAnnouncements()
        let attempts = HeldValue(0)
        let drawn = DrawnAccessibility(
            GridTemplate(loadMore: Self.load(failing: 1, attempts: attempts)) {
                ForEach(0..<4, id: \.self) { card in Text(verbatim: "Card \(card)") }
            }
            .environment(\.announcer, Announcer { heard.announce($0) })
            .environment(\.locale, Locale(identifier: "en"))
            .frame(width: 390, height: 640)
        )
        let retry = TemplatePagerLook.retryAccessibility
        await Self.drawAgain(drawn) { drawn.applied.contains(retry) }
        #expect(drawn.applied.contains(retry), "Try Again in the spinner's place")
        #expect(heard.words == ["Couldn't load"])
        try drawn.activate { $0 == retry }
        await Self.drawAgain(drawn) { attempts.value == 2 && !drawn.applied.contains(retry) }
        #expect(attempts.value == 2)
        #expect(!drawn.applied.contains(retry), "the request that ended took Try Again away")
        #expect(heard.words == ["Couldn't load"], "announced once")
    }

    @Test(
        "Try Again keeps inside the row at the largest text sizes, on a narrow phone",
        arguments: ScriptRenderingTests.textSizes
    )
    func retryAtLargeSizes(textSize: DynamicTypeSize) async throws {
        let pager = TemplatePager()
        let events = ListTemplateEvents(log: .disabled)
        await pager.endAppeared(count: 4, loadMore: { throw Offline() }, events: events)?.value
        try ComponentScripts.expectInside(
            TemplateLoadMore<ListTemplateEvents>(pager: pager, count: 4, loadMore: { throw Offline() }),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Once there's no more, the app's end row follows the cards, written at debug as it comes into view")
    func gridEnd() async {
        let sink = InMemoryLogSink()
        _ = Stage(
            GridTemplate {
                ForEach(0..<4, id: \.self) { card in Text(verbatim: "\(LogCoverageTests.appText) \(card)") }
            } end: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: sink, minimumLevel: .debug))
        )
        let written = sink.entries.filter { $0.category == GridTemplateEvents.category }
        #expect(written.filter { $0.message == "reachedEnd" }.map(\.level) == [.debug])
        let more = InMemoryLogSink()
        let loadMore: @MainActor () async throws -> Void = {}
        _ = Stage(
            GridTemplate(loadMore: loadMore) {
                ForEach(0..<4, id: \.self) { card in Text(verbatim: "Card \(card)") }
            } end: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .frame(width: 390, height: 640)
            .log(Log(category: "app", sink: more, minimumLevel: .debug))
        )
        await settle()
        #expect(!more.entries.contains { $0.message == "reachedEnd" }, "no end while there's more")
    }

    #if os(macOS)
    @Test("In a window, a list's failed request is written and stops; its end row, once there's no more, is written")
    func listInWindow() async throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let attempts = HeldValue(0)
        let failing = Self.hosted(
            ListTemplate(loadMore: Self.load(failing: 5, attempts: attempts)) {
                ForEach(0..<4, id: \.self) { row in Text(verbatim: "\(LogCoverageTests.appText) \(row)") }
            }
            .log(log)
        )
        await settle()
        failing.contentView = nil
        let ending = Self.hosted(
            ListTemplate {
                ForEach(0..<4, id: \.self) { row in Text(verbatim: "\(LogCoverageTests.appText) \(row)") }
            } end: {
                Text(verbatim: LogCoverageTests.appText)
            }
            .log(log)
        )
        await settle()
        ending.contentView = nil
        let messages = sink.entries.filter { $0.category == ListTemplateEvents.category }.map(\.message)
        #expect(messages.filter { $0.hasPrefix("loadMoreRequested") } == ["loadMoreRequested request=1"])
        #expect(messages.contains { $0.hasPrefix("pageFailed request=1 error=") }, "\(messages)")
        #expect(messages.filter { $0 == "reachedEnd" }.count == 1, "\(messages)")
        #expect(attempts.value == 1)
    }

    /// `view` in a window a phone's size, drawn, so a `List`'s rows appear: a view drawn with no window leaves them out
    /// on the Mac. The test keeps the window until it takes the view away.
    private static func hosted(_ view: some View) -> NSWindow {
        let size = CGSize(width: 390, height: 640)
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).theme(.glass))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.contentView = host
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
        return window
    }
    #endif

    /// Draws `drawn` again until `isDone`, each time after letting the main actor run what the last drawing left
    /// queued, such as the template's request: at most 20 turns, so a change that never shows fails the test.
    static func drawAgain(_ drawn: DrawnAccessibility, until isDone: () -> Bool) async {
        for _ in 0..<20 where !isDone() {
            await Task.yield()
            drawn.redraw()
        }
    }
}
