import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct OngoingBarTests {
    /// Monday, 30 November 2026, 00:53 UTC: the gallery's moment, when the tests hold a call.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)
    /// Four minutes and twelve seconds before ``moment``, as a call connected then.
    static let start = moment.addingTimeInterval(-252)

    /// A bar for a call with Asha, since ``start``, paused at `pausedAt` or running, that can end it.
    static func call(
        log: Log,
        pausedAt: Date? = nil,
        onReturn: @escaping () -> Void = {},
        onEnd: @escaping () -> Void = {}
    ) -> some View {
        OngoingBar(
            String("Return to the call with Asha"),
            systemImage: "phone.fill",
            since: start,
            pausedAt: pausedAt,
            stop: BarAction(String("End call"), systemImage: "phone.down.fill", role: .destructive, action: onEnd),
            onReturn: onReturn
        )
        .log(log)
    }

    /// The value applied to the drawn element read by `name`, in English.
    private static func element(named name: String, in drawn: DrawnAccessibility) throws -> ViewAccessibility {
        try #require(drawn.applied.first { $0.label.words?.spokenEnglish == name })
    }

    /// The entries the bar wrote, leaving out its parts'.
    private static func barEntries(_ log: ComponentLog) -> [LogCoverageTests.Written] {
        log.sink.entries.filter { $0.category == OngoingBarEvents.category }.map(LogCoverageTests.Written.init)
    }

    @Test("Activating the drawn bar returns to what runs, and its stop button stops it, each written without words")
    func actions() throws {
        let log = ComponentLog()
        var returned = 0
        var ended = 0
        let drawn = DrawnAccessibility(Self.call(log: log.log, onReturn: { returned += 1 }, onEnd: { ended += 1 }))
        try drawn.activate(named: "Return to the call with Asha")
        #expect(returned == 1)
        #expect(ended == 0)
        try drawn.activate(named: "End call")
        #expect(returned == 1)
        #expect(ended == 1)
        #expect(Self.barEntries(log).filter { $0.level == .info } == [
            LogCoverageTests.Written(.info, "returnTapped"),
            LogCoverageTests.Written(.info, "stopTapped")
        ])
    }

    @Test("It writes at notice as it appears, as what it shows changes, and as it goes")
    func showing() {
        let log = ComponentLog()
        func bar(since: Date?, pausedAt: Date? = nil, isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                OngoingBar(
                    String("Sharing your location"),
                    systemImage: "location.fill",
                    since: since,
                    pausedAt: pausedAt
                ) {}
            }
            .log(log.log)
        }
        let stage = Stage(bar(since: Self.start, isShown: true))
        stage.show(bar(since: Self.start, pausedAt: Self.moment, isShown: true))
        stage.show(bar(since: nil, isShown: true))
        stage.show(bar(since: nil, isShown: false))
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "appeared time=running stop=false"),
            LogCoverageTests.Written(.notice, "changed time=paused stop=false"),
            LogCoverageTests.Written(.notice, "changed time=none stop=false"),
            LogCoverageTests.Written(.notice, "disappeared")
        ])
    }

    /// The time was part of the button's name, so the name Voice Control showed changed every second.
    @Test("Drawn, the bar's button is named by the app's title, which Voice Control answers to, with the time as value")
    func reading() throws {
        let title = "Return to the call with Asha"
        let paused = DrawnAccessibility(Self.call(log: .disabled, pausedAt: Self.moment))
        let button = try Self.element(named: title, in: paused)
        let words = AccessibilityWords(button)
        #expect(words.value == "4 minutes, 12 seconds")
        #expect(words.inputLabels == [title])
        #expect(!button.traits.contains(.updatesFrequently), "a paused time stays as it is")
        let counting = try Self.element(named: title, in: DrawnAccessibility(Self.call(log: .disabled)))
        #expect(counting.traits.contains(.updatesFrequently), "a running time changes as VoiceOver reads it")
        #expect(AccessibilityWords(counting).inputLabels == [title])
        let shared = DrawnAccessibility(OngoingBar(String("Sharing your location"), systemImage: "location.fill") {})
        let still = try Self.element(named: "Sharing your location", in: shared)
        #expect(still.value == nil, "no time, no value")
    }

    /// A call on hold kept counting up: the bar had no way to show a time the app paused.
    @Test("A paused time shows the time it had when the app paused it, whatever the clock says now")
    func paused() {
        let content = DurationContent.running(since: Self.start, pausedAt: Self.moment)
        let later = Self.moment.addingTimeInterval(3_600)
        let reading = OngoingBarLook.accessibility(title: Text(verbatim: "On hold"), time: content, now: later)
        #expect(AccessibilityWords(reading).value == "4 minutes, 12 seconds")
        #expect(OngoingBarSummary(time: content, canStop: false).time == .paused)
        #expect(OngoingBarSummary(time: .running(since: Self.start, pausedAt: nil), canStop: true).time == .running)
        #expect(OngoingBarSummary(time: nil, canStop: true).time == .none)
    }

    @Test("Its words and symbol are one button and the stop is its own; each takes taps over the minimum area")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.call(log: .disabled))
            .map(AccessibilityStructure.init)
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

    /// The time is paused, so every drawing the check compares shows the same time beside the title.
    @Test(
        "A title in each script shows whole beside its time and stop button, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.label, textSize: textSize) { title in
            let stop = BarAction(String("End call"), systemImage: "phone.down.fill") {}
            return OngoingBar(title, systemImage: "phone.fill", since: Self.start, pausedAt: Self.moment, stop: stop) {}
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
