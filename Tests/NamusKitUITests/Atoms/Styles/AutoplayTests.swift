import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// When a video may play by itself: the rules, each decision handed out once and logged, a person's pause that outlasts
/// them, the device's settings it reads, and the view that keeps it.
@MainActor
struct AutoplayTests {
    typealias Written = LogCoverageTests.Written

    /// A video that may play by itself: shown, at least half in view, on a device whose settings let it.
    static var open: AutoplayState {
        var state = AutoplayState()
        state.isShown = true
        state.isReportedInView = true
        state.deviceAllows = true
        return state
    }

    /// Hands out `state`'s decision as the view does, into a log no test reads.
    static func decide(_ state: inout AutoplayState) -> AutoplayState.Decision? {
        state.decide(events: AutoplayEvents(log: ComponentLog().log))
    }

    @Test("A video may play by itself only half in view, with Auto-Play Video Previews on and no setting against it")
    func rules() {
        #expect(Self.open.decision == .allowed)
        var state = Self.open
        state.isReportedInView = false
        #expect(state.decision == .notAllowed(.outOfView), "less than half of it shows")
        state = Self.open
        state.isShown = false
        #expect(state.decision == .notAllowed(.outOfView), "another screen covers it")
        state = Self.open
        state.deviceAllows = false
        #expect(state.decision == .notAllowed(.settings), "Auto-Play Video Previews off, or Low Power Mode on")
        state = Self.open
        state.reducesMotion = true
        #expect(state.decision == .notAllowed(.settings), "Reduce Motion")
        state = Self.open
        state.isVoiceOverRunning = true
        #expect(state.decision == .notAllowed(.settings), "VoiceOver")
    }

    @Test("Nothing plays by itself until the view shows and its scroll view says at least half of it is in view")
    func startsHeld() {
        var state = AutoplayState()
        #expect(state.decision == .notAllowed(.outOfView))
        state.deviceAllows = true
        state.isShown = true
        #expect(state.decision == .notAllowed(.outOfView), "its scroll view hasn't said")
        #expect(AutoplayState.visibleShare == 0.5)
    }

    @Test("Out of view is said first, then a setting, then the person's pause: never more than the first that holds")
    func reasonOrder() {
        var state = Self.open
        state.bindingChanged(to: false)
        #expect(state.decision == .notAllowed(.pausedByPerson))
        state.reducesMotion = true
        #expect(state.decision == .notAllowed(.settings))
        state.isReportedInView = false
        #expect(state.decision == .notAllowed(.outOfView))
    }

    @Test("Each decision is handed out once, as it changes, and nothing while it holds")
    func decidesOnce() {
        var state = Self.open
        #expect(Self.decide(&state) == .allowed)
        #expect(Self.decide(&state) == nil, "nothing changed")
        state.reducesMotion = true
        #expect(Self.decide(&state) == .notAllowed(.settings))
        state.isVoiceOverRunning = true
        #expect(Self.decide(&state) == nil, "still a setting")
        state.isReportedInView = false
        #expect(Self.decide(&state) == .notAllowed(.outOfView), "a new reason")
    }

    @Test("A person's pause stays through scrolling away and back, until they play it again")
    func pauseStays() {
        var state = Self.open
        #expect(Self.decide(&state) == .allowed)
        state.bindingChanged(to: true)
        #expect(!state.isPausedByPerson, "the kit's own value, said back")
        state.bindingChanged(to: false)
        #expect(Self.decide(&state) == .notAllowed(.pausedByPerson))
        state.isReportedInView = false
        #expect(Self.decide(&state) == .notAllowed(.outOfView))
        state.isReportedInView = true
        #expect(Self.decide(&state) == .notAllowed(.pausedByPerson), "still paused")
        state.bindingChanged(to: true)
        #expect(Self.decide(&state) == .allowed, "they played it")
    }

    @Test("A video the kit held for a setting plays again by itself once the setting allows it: no pause of a person's")
    func ownWritesSaidBack() {
        var state = Self.open
        #expect(Self.decide(&state) == .allowed)
        state.bindingChanged(to: true)
        state.reducesMotion = true
        #expect(Self.decide(&state) == .notAllowed(.settings))
        state.bindingChanged(to: false)
        #expect(!state.isPausedByPerson, "the kit held it, not the person")
        state.reducesMotion = false
        #expect(Self.decide(&state) == .allowed)
    }

    @Test("A person may play a video a setting holds; the kit lets it play, and a pause of it still holds after")
    func personPlaysUnderSettings() {
        var state = Self.open
        state.isVoiceOverRunning = true
        #expect(Self.decide(&state) == .notAllowed(.settings))
        state.bindingChanged(to: true)
        #expect(Self.decide(&state) == nil, "the kit never stops a person's play for a setting")
        state.bindingChanged(to: false)
        state.isVoiceOverRunning = false
        #expect(Self.decide(&state) == .notAllowed(.pausedByPerson))
    }

    @Test("Leaving view stops even a video the person started")
    func leavingStops() {
        var state = Self.open
        state.isVoiceOverRunning = true
        _ = Self.decide(&state)
        state.bindingChanged(to: true)
        state.isShown = false
        let decision = Self.decide(&state)
        #expect(decision == .notAllowed(.outOfView))
        #expect(decision?.isAllowed == false, "the app is told to stop it")
    }

    @Test("Each decision is logged at debug: on, or off with why, and never which setting")
    func entries() {
        let log = ComponentLog()
        var state = Self.open
        let events = AutoplayEvents(log: log.log)
        _ = state.decide(events: events)
        state.bindingChanged(to: true)
        state.isVoiceOverRunning = true
        _ = state.decide(events: events)
        state.bindingChanged(to: false)
        state.isVoiceOverRunning = false
        _ = state.decide(events: events)
        state.bindingChanged(to: true)
        state.bindingChanged(to: false)
        _ = state.decide(events: events)
        state.isShown = false
        _ = state.decide(events: events)
        _ = state.decide(events: events)
        #expect(log.written == [
            Written(.debug, "allowed isOn=true"),
            Written(.debug, "allowed isOn=false reason=settings"),
            Written(.debug, "allowed isOn=true"),
            Written(.debug, "allowed isOn=false reason=pausedByPerson"),
            Written(.debug, "allowed isOn=false reason=outOfView")
        ])
        #expect(log.sink.entries.allSatisfy { $0.category == AutoplayEvents.category })
        #expect(AutoplayEvents.category == "ui.autoplay")
    }

    /// Off screen, SwiftUI reports the view in view once it has appeared, and reports the binding's changes after both
    /// decisions: a change it reports late, carrying the first, isn't taken for the person's pause.
    @Test("Drawn, it holds the video until it's reported in view, then lets it play, and tells the app each time")
    func drawn() {
        let log = ComponentLog()
        let player = PlayerState(mayPlay: true)
        let mayPlay = Binding(get: { player.mayPlay }, set: { player.mayPlay = $0 })
        _ = Stage(
            Text(verbatim: "Video")
                .autoplaysWhenVisible(mayPlay)
                .environment(\.autoplayDeviceSettings, .fixed(allowing: true))
                .log(log.log)
        )
        #expect(log.written == [
            Written(.debug, "allowed isOn=false reason=outOfView"),
            Written(.debug, "allowed isOn=true")
        ])
        #expect(player.mayPlay, "the app is told it may play")
    }

    @Test("It adds nothing VoiceOver reads")
    func readsNothing() {
        let video = Text(verbatim: "Video").autoplaysWhenVisible(.constant(false))
        let applied = AppliedAccessibilityReading.values(in: video)
        #expect(applied.isEmpty)
    }

    @Test("Fixed device settings say what they were given, and never change")
    func fixedSettings() async {
        #expect(AutoplayDeviceSettings.fixed(allowing: true).allows())
        #expect(!AutoplayDeviceSettings.fixed(allowing: false).allows())
        var changes = 0
        for await _ in AutoplayDeviceSettings.fixed(allowing: true).changes() {
            changes += 1
        }
        #expect(changes == 0)
    }

    #if os(macOS)
    @Test("On the Mac, which has no Auto-Play Video Previews setting, only Low Power Mode holds a video")
    func macSettings() {
        #expect(AutoplayDeviceSettings.system.allows() == !ProcessInfo.processInfo.isLowPowerModeEnabled)
    }
    #endif
}

/// The system's settings, heard off the main actor: in the whole suite the main actor draws for minutes on end, and
/// this test, waiting there to resume, ran past its time limit.
struct AutoplayDeviceSettingsTests {
    /// The stream listens from the moment it's made, so a change posted before it's read isn't lost.
    @Test("The device's settings are read again each time Low Power Mode changes", .timeLimit(.minutes(1)))
    func systemChanges() async {
        let changes = AutoplayDeviceSettings.system.changes()
        NotificationCenter.default.post(name: .NSProcessInfoPowerStateDidChange, object: nil)
        var heard = false
        for await _ in changes {
            heard = true
            break
        }
        #expect(heard)
    }
}

/// An app's player, as far as autoplay sees it: whether its video may play.
private final class PlayerState {
    var mayPlay: Bool

    init(mayPlay: Bool) {
        self.mayPlay = mayPlay
    }
}
