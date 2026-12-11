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

    @Test("It draws now, at each whole second counted back from its date, and at the date, then stops")
    func schedule() {
        let end = Self.start.addingTimeInterval(2.5)
        let dates = Array(CooldownSchedule(end: end).entries(from: Self.start, mode: .normal))
        #expect(dates == [
            Self.start,
            Self.start.addingTimeInterval(0.5),
            Self.start.addingTimeInterval(1.5),
            end
        ])
        let late = Array(CooldownSchedule(end: end).entries(from: end.addingTimeInterval(1), mode: .normal))
        #expect(late == [end.addingTimeInterval(1)], "a date that has passed draws once")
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
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        let events = CooldownButtonEvents(log: log.log)
        func change(_ previous: CooldownPhase, _ phase: CooldownPhase, title: String?) {
            CooldownButtonLook.phaseChanged(
                from: previous,
                to: phase,
                spokenTitle: title,
                events: events,
                locale: Self.english,
                announce: heard.announce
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

    @Test("A tap is written at info, never the title, and the button works until the action returns")
    func tap() async {
        let log = MoleculeLog()
        let isWorking = HeldValue(false)
        let (finished, done) = AsyncStream<Void>.makeStream()
        CooldownButtonLook.tap(isWorking: isWorking.binding, events: CooldownButtonEvents(log: log.log)) {
            done.finish()
        }
        #expect(isWorking.value, "working as soon as it's tapped")
        for await _ in finished {}
        await Task.yield()
        #expect(!isWorking.value, "ready again once the action returned")
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped")])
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
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let cooling = CooldownButton(MoleculeDirection.probe(MoleculeDirection.red), availableAt: .distantFuture) {}
        try MoleculeDirection.expectDraws(cooling, width: 280, height: 60, family: family, direction: direction)
        let ready = CooldownButton(MoleculeDirection.probe(MoleculeDirection.red), availableAt: .distantPast) {}
        try MoleculeDirection.expectDraws(ready, width: 280, height: 60, family: family, direction: direction)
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
