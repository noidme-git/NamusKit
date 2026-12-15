import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The onboarding template: where Continue and Skip go, what it writes, what its proxy does to the app's page, its page
/// indicator and what VoiceOver reads, the pages held still and faded where motion is reduced, that it never moves on
/// by itself, and its layout in both directions and at the largest text size.
@MainActor
struct OnboardingTemplateTests {
    @Test("Continue goes to the next page, and on the last page, or past it, completes")
    func continues() {
        #expect(OnboardingTemplateLook.next(after: 0, count: 3) == .page(1))
        #expect(OnboardingTemplateLook.next(after: 1, count: 3) == .page(2))
        #expect(OnboardingTemplateLook.next(after: 2, count: 3) == .complete)
        #expect(OnboardingTemplateLook.next(after: 7, count: 3) == .complete)
        #expect(OnboardingTemplateLook.next(after: 0, count: 0) == .complete)
    }

    @Test("Skip goes to the last page from any page before it, and does nothing on the last")
    func skips() {
        #expect(OnboardingTemplateLook.skip(from: 0, count: 4) == 3)
        #expect(OnboardingTemplateLook.skip(from: 2, count: 4) == 3)
        #expect(OnboardingTemplateLook.skip(from: 3, count: 4) == nil)
        #expect(OnboardingTemplateLook.skip(from: 0, count: 1) == nil)
        #expect(OnboardingTemplateLook.skip(from: 0, count: 0) == nil)
    }

    @Test("The events write each page at debug, from 0, a skip at info with the page it left, and completing at info")
    func entries() {
        let log = ComponentLog()
        let events = OnboardingTemplateEvents(log: log.log)
        events.page(2)
        events.skipped(atPage: 1)
        events.completed()
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "page index=2"),
            LogCoverageTests.Written(.info, "skipped atPage=1"),
            LogCoverageTests.Written(.info, "completed")
        ])
        #expect(log.sink.entries.map(\.category) == Array(repeating: OnboardingTemplateEvents.category, count: 3))
    }

    @Test("Drawn under a log, it writes each page it shows, never the app's words")
    func drawnPages() {
        let log = ComponentLog()
        func onboarding(page: Int) -> some View {
            OnboardingTemplate(page: .constant(page)) {
                Text(verbatim: LogCoverageTests.appText)
                Text(verbatim: LogCoverageTests.appText)
            } complete: {}
            .frame(width: 390, height: 640)
            .log(log.log)
        }
        let stage = Stage(onboarding(page: 0))
        stage.show(onboarding(page: 1))
        let written = log.sink.entries.filter { $0.category == OnboardingTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.debug, "page index=0"),
            LogCoverageTests.Written(.debug, "page index=1")
        ])
        #expect(!log.sink.entries.contains { $0.message.contains(LogCoverageTests.appText) })
    }

    @Test("Through its proxy, Continue moves the page on, Skip goes to the last page, and Continue there completes")
    func proxyMoves() throws {
        let log = ComponentLog()
        let host = OnboardingHostState()
        let stage = Stage(OnboardingHost(state: host, page: host.page.value).log(log.log))
        let first = try #require(host.proxy)
        #expect(first.page == 0)
        #expect(first.count == 3)
        #expect(!first.isLast)
        first.next()
        #expect(host.page.value == 1)
        stage.show(OnboardingHost(state: host, page: host.page.value).log(log.log))
        try #require(host.proxy).skip()
        #expect(host.page.value == 2)
        stage.show(OnboardingHost(state: host, page: host.page.value).log(log.log))
        let last = try #require(host.proxy)
        #expect(last.isLast)
        last.skip()
        #expect(host.page.value == 2)
        last.next()
        #expect(host.completions == 1)
        #expect(host.page.value == 2)
        let written = log.sink.entries.filter { $0.category == OnboardingTemplateEvents.category }
        #expect(written.map(LogCoverageTests.Written.init) == [
            LogCoverageTests.Written(.notice, "appeared phase=loaded"),
            LogCoverageTests.Written(.debug, "page index=0"),
            LogCoverageTests.Written(.debug, "page index=1"),
            LogCoverageTests.Written(.info, "skipped atPage=1"),
            LogCoverageTests.Written(.debug, "page index=2"),
            LogCoverageTests.Written(.info, "completed")
        ])
    }

    @Test("It never moves on by itself: drawn again and again on a clock that never waits, the page stays put")
    func neverMovesOnByItself() {
        let host = OnboardingHostState()
        func onboarding() -> some View {
            OnboardingHost(state: host, page: host.page.value)
                .environment(\.viewClock, ViewClock(ImmediateClock()))
        }
        let stage = Stage(onboarding())
        stage.show(onboarding())
        stage.show(onboarding())
        #expect(host.page.value == 0)
        #expect(host.completions == 0)
    }

    @Test("Its page indicator counts the app's pages and the last page, and says which one shows")
    func indicator() {
        let applied = AppliedAccessibilityReading.values(
            in: OnboardingTemplate(page: .constant(1)) {
                Text(verbatim: "Welcome")
                Text(verbatim: "Calls")
            } finalPage: { _ in
                Text(verbatim: "Notifications")
            } complete: {}
            .frame(width: 390, height: 640)
        )
        #expect(applied.contains(PageIndicatorLook.accessibility(page: 1, count: 3)))
    }

    @Test("VoiceOver reads the page that shows and skips the pages beside it")
    func readsThePageThatShows() {
        let applied = AppliedAccessibilityReading.values(
            in: OnboardingTemplate(page: .constant(1)) {
                Text(verbatim: "Welcome")
                Text(verbatim: "Calls")
            } finalPage: { _ in
                Text(verbatim: "Notifications")
            } complete: {}
            .frame(width: 390, height: 640)
        )
        #expect(OnboardingTemplateLook.page(isCurrent: false).isHidden)
        #expect(!OnboardingTemplateLook.page(isCurrent: true).isHidden)
        #expect(OnboardingTemplateLook.page(isCurrent: true).element == .container)
        #expect(applied.filter { $0 == OnboardingTemplateLook.page(isCurrent: false) }.count == 2)
    }

    @Test("The app's bar is drawn with the pages, given a proxy that knows the last page")
    func barIsDrawn() throws {
        let onboarding = OnboardingTemplate(page: .constant(0)) {
            Text(verbatim: "Welcome")
        } bar: { onboarding in
            ComponentDirection.probe(onboarding.isLast ? ComponentDirection.red : ComponentDirection.blue)
        } complete: {}
        .frame(width: 390, height: 640)
        let drawn = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: onboarding,
            family: .solid,
            direction: .leftToRight
        )
        #expect(drawn != nil)
    }

    @Test("Where motion is reduced, a page holds its place and fades by how far out it has gone, toward either edge")
    func fades() {
        typealias Fade = OnboardingTemplateLook.Fade
        #expect(OnboardingTemplateLook.fade(progress: 0, width: 400) == Fade(shift: 0, opacity: 1))
        #expect(OnboardingTemplateLook.fade(progress: 0.25, width: 400) == Fade(shift: -100, opacity: 0.75))
        #expect(OnboardingTemplateLook.fade(progress: -0.5, width: 400) == Fade(shift: 200, opacity: 0.5))
        #expect(OnboardingTemplateLook.fade(progress: 1, width: 400) == Fade(shift: -400, opacity: 0))
        #expect(OnboardingTemplateLook.fade(progress: 3, width: 400) == Fade(shift: -400, opacity: 0))
        #expect(OnboardingTemplateLook.fade(progress: -1, width: 0) == Fade(shift: 0, opacity: 0))
    }

    @Test(
        "Drawn with motion reduced or not, the page that shows draws and the page after it doesn't",
        arguments: [false, true]
    )
    func drawsThePageThatShows(reducesMotion: Bool) throws {
        let onboarding = OnboardingTemplate(page: .constant(0)) {
            ComponentDirection.probe(ComponentDirection.red)
            ComponentDirection.probe(ComponentDirection.blue)
        } complete: {}
        .frame(width: 390, height: 640)
        .environment(\._accessibilityReduceMotion, reducesMotion)
        let shown = try ComponentDirection.centre(
            of: ComponentDirection.red,
            in: onboarding,
            family: .solid,
            direction: .leftToRight
        )
        let next = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: onboarding,
            family: .solid,
            direction: .leftToRight
        )
        #expect(shown != nil)
        #expect(next == nil)
    }

    @Test("Where motion is reduced, the shift of the page after the one that shows brings it onto that page")
    func shiftsOntoThePageThatShows() throws {
        let pages = ScrollView(.horizontal) {
            HStack(spacing: 0) {
                ComponentDirection.probe(ComponentDirection.red)
                    .containerRelativeFrame(.horizontal)
                ComponentDirection.probe(ComponentDirection.blue)
                    .containerRelativeFrame(.horizontal)
                    .scrollTransition(.interactive(timingCurve: .linear), axis: .horizontal) { effect, phase in
                        effect.offset(x: OnboardingTemplateLook.fade(progress: phase.value, width: 390).shift)
                    }
            }
        }
        .frame(width: 390, height: 200)
        let shifted = try ComponentDirection.centre(
            of: ComponentDirection.blue,
            in: pages,
            family: .solid,
            direction: .leftToRight
        )
        #expect(shifted != nil)
    }

    @Test(
        "A page's content leads: its first part is on the left, or on the right right to left",
        arguments: ComponentDirection.directions
    )
    func pageLeads(direction: LayoutDirection) throws {
        let onboarding = OnboardingTemplate(page: .constant(0)) {
            HStack {
                ComponentDirection.probe(ComponentDirection.red)
                Spacer()
                ComponentDirection.probe(ComponentDirection.blue)
            }
        } complete: {}
        .frame(width: 390, height: 640)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: onboarding,
            family: .solid,
            direction: direction
        )
    }

    @Test("At the largest text size a page's title and body scroll inside the screen, above the indicator and the bar")
    func largestText() throws {
        let onboarding = OnboardingTemplate(page: .constant(0)) {
            VStack {
                Text(verbatim: "Your messages stay between you and the people you send them to")
                Text(verbatim: "Nobody else can read them, not even us. Calls are private too, wherever you are.")
            }
            Text(verbatim: "Calls")
        } bar: { _ in
            Text(verbatim: "Continue · Skip")
        } complete: {}
        .environment(\.dynamicTypeSize, .accessibility5)
        try ComponentDirection.expectDraws(
            onboarding,
            width: 390,
            height: 640,
            family: .solid,
            direction: .leftToRight
        )
    }
}

/// What a test's onboarding keeps: the app's page, the proxy its bar was last given, and how often it completed.
@MainActor
final class OnboardingHostState {
    /// The page, as the app's state holds it.
    let page = HeldValue(0)
    /// The proxy the bar was last given.
    var proxy: OnboardingProxy?
    /// How many times the template completed.
    var completions = 0

    /// Keeps `proxy`, and returns nothing to draw.
    func keep(_ proxy: OnboardingProxy) -> EmptyView {
        self.proxy = proxy
        return EmptyView()
    }
}

/// Two pages and a last page, as an app's onboarding holds them, its page kept in `state`.
struct OnboardingHost: View {
    let state: OnboardingHostState
    /// The page as the app last drew it, so a move draws the host again, as an app's observed state does.
    let page: Int

    var body: some View {
        OnboardingTemplate(page: state.page.binding) {
            Text(verbatim: LogCoverageTests.appText)
            Text(verbatim: LogCoverageTests.appText)
        } finalPage: { _ in
            Text(verbatim: LogCoverageTests.appText)
        } bar: { onboarding in
            state.keep(onboarding)
        } complete: {
            state.completions += 1
        }
        .frame(width: 390, height: 640)
    }
}
