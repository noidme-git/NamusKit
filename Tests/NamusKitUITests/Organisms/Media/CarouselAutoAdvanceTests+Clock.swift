import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The carousel itself on a hand-moved clock: it moves on as its wait ends, from page to page and back to the first,
/// and starts no wait where it must stay still.
extension CarouselAutoAdvanceTests {
    /// The carousel at `page`, drawn with the view's clock on `clock`, moving on each five seconds, in a scene at
    /// `scenePhase`: drawn to an image, a view is in no scene, which reads as the background.
    static func timed(
        page: HeldValue<Int>,
        clock: ManualClock,
        accessibility: ForcedAccessibility = [],
        scenePhase: ScenePhase = .active
    ) -> some View {
        Carousel(String("Offers"), pages, selection: page.binding, autoAdvance: .seconds(5)) { page in
            Text(verbatim: page.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 300, height: 200)
        .environment(\.viewClock, ViewClock(clock))
        .environment(\.forcedAccessibility, accessibility)
        .environment(\.scenePhase, scenePhase)
    }

    // No time limit, as with the kit's other drawn tests on the view's clock: in the whole suite this test waits its
    // turn on the main actor behind every other test's drawing, so its time measures the suite, not the carousel.
    @Test("Drawn, it moves on each five seconds on the view's clock, and from the last page back to the first")
    func movesOnTheViewsClock() async throws {
        let clock = ManualClock()
        let page = HeldValue(0)
        let stage = Stage(Self.timed(page: page, clock: clock))
        for next in [1, 2, 0] {
            await clock.waitForSleepers(count: 1)
            clock.advance(by: .seconds(4))
            await settle()
            try #require(page.value == (next + 2) % 3, "not before its five seconds: \(page.value)")
            clock.advance(by: .seconds(1))
            await settle()
            #expect(page.value == next)
            // The app's state shows the page it moved to, and the next wait starts from there.
            stage.show(Self.timed(page: page, clock: clock))
            await settle()
        }
    }

    @Test("Drawn under Reduce Motion, or with its app in the background, it starts no wait and stays on its page")
    func stillWithoutAWait() async {
        let reduced = ManualClock()
        let page = HeldValue(0)
        // Each stage stays drawn through its check: a wait that started, then went with the drawing, would leave
        // no sleeper either.
        let still = Stage(Self.timed(page: page, clock: reduced, accessibility: .reducesMotion))
        await settle()
        withExtendedLifetime(still) {
            #expect(reduced.sleeperCount == 0)
        }
        let background = ManualClock()
        let away = Stage(Self.timed(page: page, clock: background, scenePhase: .background))
        await settle()
        withExtendedLifetime(away) {
            #expect(background.sleeperCount == 0)
        }
        #expect(page.value == 0)
    }

    /// The carousel read VoiceOver alone, not the kit's one probe: under Switch Control its pages moved on, and a
    /// person stepping through them lost their place.
    @Test("Drawn where VoiceOver or Switch Control runs, it starts no wait, shows no Pause, and stays on its page")
    func stillUnderAssistiveTechnology() async {
        let clock = ManualClock()
        let page = HeldValue(0)
        let carousel = Self.timed(page: page, clock: clock).environment(\.assistiveTechnologyOverride, true)
        let still = Stage(carousel)
        await settle()
        withExtendedLifetime(still) {
            #expect(clock.sleeperCount == 0)
        }
        let applied = AppliedAccessibilityReading.values(in: carousel)
        #expect(!applied.contains(Self.pauseButton) && !applied.contains(Self.playButton), "nothing to pause")
        #expect(page.value == 0)
    }
}
