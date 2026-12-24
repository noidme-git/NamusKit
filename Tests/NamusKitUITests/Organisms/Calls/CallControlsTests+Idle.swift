import NamusKitCore
import NamusKitTesting
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// When a call's controls hide on a video call: the idle wait on the view's clock, what holds them on screen, and a
/// tile used before the wait ends.
extension CallControlsTests {
    @Test("On a video call they wait the idle time on the view's clock, then hide; a wait cancelled hides nothing")
    func idleTime() async {
        let clock = ImmediateClock()
        #expect(await CallControlsLook.idles(for: .seconds(5), stopwatch: Stopwatch(clock)))
        #expect(clock.sleeps == [.seconds(5)])
        let wait = Task { await CallControlsLook.idles(for: .seconds(5), stopwatch: Stopwatch(ManualClock())) }
        wait.cancel()
        #expect(await wait.value == false)
    }

    /// Whether shown controls wait to hide with `assistiveTechnologyRuns`, choosing and focus as given.
    static func waits(
        isShown: Bool? = true,
        assistiveTechnologyRuns: Bool = false,
        isChoosing: Bool = false,
        isFocused: Bool = false
    ) -> Bool {
        CallControlsLook.waitsToHide(
            isShown: isShown,
            assistiveTechnologyRuns: assistiveTechnologyRuns,
            isChoosing: isChoosing,
            isFocused: isFocused
        )
    }

    @Test("They never hide while VoiceOver or Switch Control runs, and show again when one starts")
    func assistiveTechnology() {
        #expect(Self.waits())
        #expect(!Self.waits(assistiveTechnologyRuns: true))
        #expect(!Self.waits(isShown: false))
        #expect(!Self.waits(isShown: nil), "the app gave no isShown")
        #expect(CallControlsLook.showsAgain(isShown: false, assistiveTechnologyRuns: true))
        #expect(!CallControlsLook.showsAgain(isShown: true, assistiveTechnologyRuns: true))
        #expect(!CallControlsLook.showsAgain(isShown: false, assistiveTechnologyRuns: false))
        #expect(!CallControlsLook.showsAgain(isShown: nil, assistiveTechnologyRuns: true))
    }

    /// The controls read VoiceOver and Switch Control themselves, not the kit's one probe, so only those settings,
    /// never the probe, held them on screen.
    @Test("Drawn where VoiceOver or Switch Control runs, they start no wait to hide, and hidden ones show again")
    func assistiveTechnologyDrawn() async {
        func controls(isShown: HeldValue<Bool>, clock: ManualClock) -> some View {
            CallControls(Self.video, backdrop: .media, isShown: isShown.binding) { _ in }
                .frame(width: 390)
                .environment(\.viewClock, ViewClock(clock))
                .environment(\.assistiveTechnologyOverride, true)
        }
        let clock = ManualClock()
        let shown = Stage(controls(isShown: HeldValue(true), clock: clock))
        await settle()
        withExtendedLifetime(shown) {
            #expect(clock.sleeperCount == 0, "no wait to hide them")
        }
        let hidden = HeldValue(false)
        _ = Stage(controls(isShown: hidden, clock: ManualClock()))
        #expect(hidden.value, "shown again")
    }

    @Test("Keyboard focus on a tile, or the speaker shown as the audio menu, which may be open, holds them on screen")
    func held() async {
        #expect(!Self.waits(isChoosing: true))
        #expect(!Self.waits(isFocused: true))
        func controls(outputs: [CallControls.AudioOutput], clock: ManualClock) -> some View {
            CallControls(Self.video, audioOutputs: outputs, backdrop: .media, isShown: .constant(true)) { _ in }
                .frame(width: 390)
                .environment(\.viewClock, ViewClock(clock))
        }
        let menuClock = ManualClock()
        let menu = DrawnAccessibility(controls(outputs: Self.outputs, clock: menuClock))
        await settle()
        menu.draw()
        await settle()
        #expect(menu.applied.contains(ActionTileLook.choiceAccessibility(chosen: Text(verbatim: "Headphones"))))
        #expect(menuClock.sleeperCount == 0, "no wait runs while the speaker is the menu")
        // With the speaker a toggle, the same controls wait to hide.
        let toggleClock = ManualClock()
        let toggle = DrawnAccessibility(controls(outputs: [], clock: toggleClock))
        await toggleClock.waitForSleepers(count: 1)
        let speaker = ActionTileLook.accessibility(isToggle: true, isOn: false, badgeCount: 0, progress: nil)
        #expect(toggle.applied.contains(speaker))
    }

    /// What an action tile that isn't a toggle gives VoiceOver.
    static let actionTile = ActionTileLook.accessibility(isToggle: false, isOn: false, badgeCount: 0, progress: nil)

    @Test("On a video call they hide once the idle time passes on the view's clock; a tile used first waits again")
    func hidesWhenIdle() async throws {
        let clock = ManualClock()
        let isShown = HeldValue(true)
        var performed: [CallControls.Control] = []
        let drawn = DrawnAccessibility(
            CallControls(Self.video, backdrop: .media, isShown: isShown.binding) { performed.append($0) }
                .frame(width: 390)
                .environment(\.viewClock, ViewClock(clock))
        )
        await clock.waitForSleepers(count: 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(5)))
        clock.advance(by: .seconds(4))
        // Flip, the first tile that isn't a toggle, activated as VoiceOver's double tap does, before they hide.
        try drawn.activate { $0 == Self.actionTile }
        drawn.draw()
        await settle()
        await clock.waitForSleepers(count: 1)
        #expect(clock.sleeperCount == 1)
        #expect(clock.nextDeadline == TestInstant(offset: .seconds(9)), "the use starts the wait again")
        clock.advance(by: .seconds(4))
        await settle()
        #expect(isShown.value, "four seconds after the use, they still show")
        clock.advance(by: .seconds(1))
        await settle()
        #expect(!isShown.value)
        #expect(performed == [.flipCamera])
    }
}
