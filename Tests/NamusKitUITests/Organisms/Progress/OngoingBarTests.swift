import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct OngoingBarTests {
    /// Four minutes and twelve seconds before a fixed moment, as a call connected then.
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    /// A bar for a call with Asha, running since ``start``, that can end it.
    static func call(log: Log, onReturn: @escaping () -> Void = {}, onEnd: @escaping () -> Void = {}) -> some View {
        OngoingBar(
            String("Return to the call with Asha"),
            systemImage: "phone.fill",
            since: start,
            stop: BarAction(String("End call"), systemImage: "phone.down.fill", role: .destructive, action: onEnd),
            onReturn: onReturn
        )
        .log(log)
    }

    @Test("Tapping the bar returns to what runs, and its stop button stops it, each written at info without words")
    func actions() {
        let log = ComponentLog()
        var returned = 0
        var ended = 0
        _ = Stage(Self.call(log: log.log, onReturn: { returned += 1 }, onEnd: { ended += 1 }))
        let events = OngoingBarEvents(log: log.log)
        OngoingBarLook.returnTo(events: events) { returned += 1 }
        let stop = BarAction(String("End call")) { ended += 1 }
        OngoingBarLook.stop(stop, events: events)
        #expect(returned == 1)
        #expect(ended == 1)
        #expect(log.written.filter { $0.level == .info } == [
            LogCoverageTests.Written(.info, "returnTapped"),
            LogCoverageTests.Written(.info, "stopTapped")
        ])
    }

    @Test("It writes at notice as it appears, as what it shows changes, and as it goes")
    func showing() {
        let log = ComponentLog()
        func bar(since: Date?, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                OngoingBar(String("Sharing your location"), systemImage: "location.fill", since: since) {}
            }
            .log(log.log)
        }
        let stage = Stage(bar(since: Self.start, isShown: true))
        stage.show(bar(since: nil, isShown: true))
        stage.show(bar(since: nil, isShown: false))
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "appeared running=true stop=false"),
            LogCoverageTests.Written(.notice, "changed running=false stop=false"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
    }

    @Test("Its words and symbol are one button, read by the app's title and the running time; stop is its own button")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.call(log: .disabled))
            .map(AccessibilityStructure.init)
        // The bar's button and the stop button each take taps over the minimum area.
        #expect(applied.filter { $0 == AccessibilityStructure(ButtonChromeLook.labelAccessibility) }.count >= 2)
        #expect(applied.contains(AccessibilityStructure(OngoingBarLook.symbolAccessibility)))
        #expect(OngoingBarLook.symbolAccessibility.isHidden, "the symbol is decoration: the title says what runs")
    }

    @Test(
        "It draws inside its frame in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        // Room round the bar for the shadow the elevated family gives its surface.
        try ComponentDirection.expectDraws(
            Self.call(log: .disabled).padding(20),
            width: 380,
            height: 100,
            family: family,
            direction: direction
        )
    }

    /// A running time ticks between the drawings the check compares, so the title is checked beside a stop button.
    @Test(
        "A title in each script shows whole, wrapping at the largest sizes, inside the bar",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { title in
            let stop = BarAction(String("End call"), systemImage: "phone.down.fill") {}
            return OngoingBar(title, systemImage: "phone.fill", stop: stop) {}
        }
    }

    @Test("Its padding comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(OngoingBarMetrics(OngoingBarTokens(), in: theme).padding == theme.spacing.small)
        let custom = OngoingBarMetrics(OngoingBarTokens(padding: 6), in: theme)
        #expect(custom.padding == TokenSafety.length((6 * theme.density.scale).rounded()))
    }
}
