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

    /// The tap ran the app's action in a task of its own, which nothing cancelled when the button went.
    @Test("A tap is written at info, never the title, and starts the work only where none is running")
    func tap() {
        let log = ComponentLog()
        let events = CooldownButtonEvents(log: log.log)
        let work = CooldownButtonWork()
        CooldownButtonLook.tap(work, events: events)
        #expect(work.isWorking, "the button's task runs the action")
        CooldownButtonLook.tap(work, events: events)
        #expect(work.taps == 1, "one at a time: the second tap doesn't start the task again")
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
    }

    /// The button's task was keyed on whether the action works, so SwiftUI, starting it again as the button came back
    /// on screen while the action worked, ran the action a second time for one tap.
    @Test("A tap runs the app's action once, even where the button's task starts again for it while the action works")
    func oneRunPerTap() async {
        let work = CooldownButtonWork()
        let runs = HeldValue(0)
        let (started, starting) = AsyncStream<Void>.makeStream()
        let (returns, returning) = AsyncStream<Void>.makeStream()
        #expect(work.tap())
        // The button's task for the tap, whose action still works when the button comes back.
        let first = Task {
            await work.run {
                runs.value += 1
                starting.finish()
                for await _ in returns {}
            }
        }
        for await _ in started {}
        // The button went and came back, as after a pop back: SwiftUI starts its task again, for the same tap.
        await work.run { runs.value += 1 }
        #expect(runs.value == 1, "the tap ran the action once")
        #expect(work.isWorking, "the button works until that action returns")
        returning.finish()
        await first.value
        #expect(!work.isWorking, "it takes taps again once the action returned")
        #expect(work.tap())
        await work.run { runs.value += 1 }
        #expect(runs.value == 2, "a new tap runs the action once")
        #expect(!work.isWorking)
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
