import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CooldownButtonTests {
    static let english = Locale(identifier: "en_IN")
    /// A fixed moment the tests count from.
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("Before its date it cools down, at and after it it's ready, and while its action works it's working")
    func phase() {
        let end = Self.start.addingTimeInterval(28)
        #expect(CooldownPhase(now: Self.start, availableAt: end, isWorking: false) == .cooling)
        #expect(CooldownPhase(now: end, availableAt: end, isWorking: false) == .ready)
        #expect(CooldownPhase(now: end.addingTimeInterval(5), availableAt: end, isWorking: false) == .ready)
        #expect(CooldownPhase(now: end, availableAt: end, isWorking: true) == .working)
    }

    @Test("The seconds left round up, so the last second reads 1, and read 0 once it's available")
    func secondsLeft() {
        let end = Self.start.addingTimeInterval(27.2)
        #expect(CooldownPhase.secondsLeft(now: Self.start, availableAt: end) == 28)
        #expect(CooldownPhase.secondsLeft(now: end.addingTimeInterval(-0.1), availableAt: end) == 1)
        #expect(CooldownPhase.secondsLeft(now: end, availableAt: end) == 0)
        #expect(CooldownPhase.secondsLeft(now: end.addingTimeInterval(60), availableAt: end) == 0)
    }

    @Test("Cooling, VoiceOver hears Available in 28 seconds, updating often; working, In progress; ready, its title")
    func words() {
        let cooling = CooldownButtonLook.accessibility(phase: .cooling, secondsLeft: 28, locale: Self.english)
        #expect(AccessibilityWords(cooling).value == "Available in 28 seconds")
        #expect(cooling.traits.contains(.updatesFrequently))
        #expect(cooling.label == .own, "Voice Control names it by its title")
        let working = CooldownButtonLook.accessibility(phase: .working, secondsLeft: 0, locale: Self.english)
        #expect(AccessibilityWords(working).value == "In progress")
        let ready = CooldownButtonLook.accessibility(phase: .ready, secondsLeft: 0, locale: Self.english)
        #expect(ready.value == nil)
        #expect(ready.label == .own)
    }

    @Test("Turning ready after cooling down is announced once, by name where the kit can read it")
    func readyAnnounced() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CooldownButtonEvents(log: log.log)
        func change(_ previous: CooldownPhase, _ phase: CooldownPhase, title: String?) {
            CooldownButtonLook.phaseChanged(
                from: previous,
                to: phase,
                spokenTitle: title,
                events: events,
                locale: Self.english,
                announcer: Announcer { heard.announce($0) }
            )
        }
        change(.cooling, .cooling, title: "Resend code")
        change(.cooling, .ready, title: "Resend code")
        change(.ready, .working, title: "Resend code")
        change(.working, .ready, title: "Resend code")
        change(.cooling, .ready, title: nil)
        change(.ready, .ready, title: nil)
        #expect(heard.words == ["Resend code is available", "Available now"])
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "phaseChanged phase=cooling"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=ready"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=working"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=ready"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=ready"),
            LogCoverageTests.Written(.debug, "phaseChanged phase=ready")
        ])
    }

    @Test("A tap is written at info, never the title, and starts the app's action only where none works")
    func tap() {
        let log = ComponentLog()
        let events = CooldownButtonEvents(log: log.log)
        #expect(CooldownButtonLook.tap(isWorking: false, events: events), "the action starts")
        #expect(!CooldownButtonLook.tap(isWorking: true, events: events), "one at a time: none while it works")
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
    }

    /// Activating the button, as VoiceOver's double tap, Voice Control's "Tap" and Full Keyboard Access do, pressed the
    /// system's button, which no drawing off screen can, so no test could follow a person's tap through the button.
    @Test("Activating it while ready runs a tap's own: the app's action starts, and the button works until it ends")
    func activationTaps() async throws {
        let gate = LoadGate()
        let cooling = DrawnAccessibility(
            CooldownButton(String("Resend code"), availableAt: .distantFuture) { await gate.load() }
        )
        #expect(throws: DrawnAccessibility.Missing.self, "cooling, it takes no tap") { try cooling.activate() }
        let drawn = DrawnAccessibility(
            CooldownButton(String("Resend code"), availableAt: .distantPast) { await gate.load() }
        )
        try drawn.activate()
        await settle()
        drawn.draw()
        await settle()
        #expect(gate.started == 1, "the app's action runs once")
        let working = CooldownButtonLook.accessibility(phase: .working, secondsLeft: 0, locale: Self.english)
        #expect(drawn.applied.contains(working), "In progress while it works")
        #expect(throws: DrawnAccessibility.Missing.self, "and it takes no tap") { try drawn.activate() }
        gate.open()
        await settle()
        drawn.draw()
        #expect(!drawn.applied.contains(working), "ready again once the action returned")
        #expect(gate.started == 1)
    }

    /// The button ran the app's action in its own task, so the button going, as when a help screen was pushed over it,
    /// cancelled the action: a code that was never sent, and nothing said so. A button that comes back with its state,
    /// as after a pop back, waits for the action as AwaitedWorkTests shows, since the action is the runner's.
    @Test("A tap's action runs once, to its end, after the button has gone; a button drawn again doesn't run it")
    func oneRunPerTap() async throws {
        let gate = LoadGate()
        func button() -> some View {
            CooldownButton(String("Resend code"), availableAt: .distantPast) { await gate.load() }
        }
        let drawn = DrawnAccessibility(button())
        try drawn.activate()
        await settle()
        drawn.draw()
        await settle()
        try #require(gate.started == 1, "the app is sending the code")
        drawn.show(EmptyView())
        await settle()
        gate.open()
        await settle()
        #expect(gate.finished == 1, "the code went")
        #expect(gate.cancelled == 0, "never cut short as the button went")
        drawn.show(button())
        await settle()
        drawn.draw()
        await settle()
        #expect(gate.started == 1, "a button drawn again never runs it again")
    }

    @Test("As drawn while cooling, the button carries its time left and takes taps over the minimum with its ring")
    func drawn() {
        let button = CooldownButton(String("Resend code"), availableAt: .distantFuture) {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains { $0.traits.contains(.updatesFrequently) && $0.value != nil })
        #expect(applied.contains(.hidden), "the countdown, read as the value")
    }

    @Test(
        "Its title and time left draw inside it in both directions, the title leading, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let cooling = CooldownButton(ComponentDirection.probe(ComponentDirection.red), availableAt: .distantFuture) {}
        try ComponentDirection.expectDraws(cooling, width: 280, height: 60, family: family, direction: direction)
        let ready = CooldownButton(ComponentDirection.probe(ComponentDirection.red), availableAt: .distantPast) {}
        try ComponentDirection.expectDraws(ready, width: 280, height: 60, family: family, direction: direction)
    }

    @Test("Its tokens set its tone and the space before the time left, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(CooldownButtonTokens().resolvedTone == .accent)
        #expect(CooldownButtonTokens().spacing(in: theme) == theme.spacing.small)
        let custom = CooldownButtonTokens().overridden(by: CooldownButtonTokens(tone: .success))
        #expect(custom.resolvedTone == .success)
        #expect(Theme.Components().names(differingFrom: Theme.Components(cooldownButton: custom)) == ["cooldownButton"])
    }
}
