import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// ``EmptyState``'s failure, with its Try Again button.
@MainActor
struct EmptyStateFailureTests {
    static let english = Locale(identifier: "en_IN")

    @Test("A retry that works shows a spinner while it runs, writes its tap and run, and announces nothing")
    func retryWorks() async {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        var shown: [Bool] = []
        var runs = 0
        await EmptyStateLook.retry(
            EmptyStateRetry { runs += 1 },
            events: EmptyStateEvents(log: log.log),
            locale: Self.english,
            setRetrying: { shown.append($0) },
            announce: heard.announce
        )
        #expect(runs == 1)
        #expect(shown == [true, false])
        #expect(heard.words.isEmpty)
        #expect(log.written == [
            LogCoverageTests.Written(.info, "retryTapped"),
            LogCoverageTests.Written(.debug, "retrying isOn=true"),
            LogCoverageTests.Written(.debug, "retrying isOn=false")
        ])
    }

    @Test("A retry that fails again is announced as Still couldn't load, and its error written at warning")
    func retryFails() async {
        let log = MoleculeLog()
        let heard = HeardAnnouncements()
        var shown: [Bool] = []
        await EmptyStateLook.retry(
            EmptyStateRetry { throw FakeLoadFailure.offline },
            events: EmptyStateEvents(log: log.log),
            locale: Self.english,
            setRetrying: { shown.append($0) },
            announce: heard.announce
        )
        #expect(shown == [true, false])
        #expect(heard.words == ["Still couldn't load"])
        #expect(log.written.contains(LogCoverageTests.Written(.warning, "retryFailed error=FakeLoadFailure.offline")))
        #expect(log.written.last == LogCoverageTests.Written(.debug, "retrying isOn=false"))
    }

    @Test("A failure is an empty state with actions, which its log calls a failure")
    func summary() {
        let failure = EmptyState(failure: String("Couldn't load"), description: Text(verbatim: "Offline")) {}
        #expect(failure.summary == EmptyStateSummary(isFailure: true, hasDescription: true, hasActions: true))
        #expect(failure.summary.kind == "failure")
        #expect(EmptyState(String("Nothing here"), systemImage: "tray").summary.kind == "empty")
    }

    @Test("While it retries, VoiceOver hears the button In progress; at rest, its title alone")
    func words() {
        #expect(AccessibilityWords(EmptyStateLook.retryAccessibility(isRetrying: true)).value == "In progress")
        #expect(EmptyStateLook.retryAccessibility(isRetrying: false).value == nil)
        #expect(EmptyStateLook.retryAccessibility(isRetrying: false).label == .own)
        #expect(BuiltStrings.string(EmptyStateLook.tryAgainWords, in: Self.english) == "Try Again")
    }

    /// The button is the kit's primary button, whose chrome draws the theme's focus ring; Voice Control names it by
    /// the title it shows, Try Again.
    @Test("The Try Again button carries the primary button's chrome, which draws the keyboard's focus ring")
    func focusRing() {
        let applied = AppliedAccessibilityReading.values(in: EmptyStateRetryButton(retry: EmptyStateRetry {}))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(EmptyStateLook.retryAccessibility(isRetrying: false)))
    }

    @Test("Its symbol is the theme's failure symbol, from its tokens, unless the app gives its own")
    func symbol() {
        #expect(EmptyStateLook.failureSymbol(EmptyStateTokens()) == "exclamationmark.triangle")
        #expect(EmptyStateLook.failureSymbol(EmptyStateTokens(failureSymbol: "wifi.slash")) == "wifi.slash")
    }

    @Test(
        "A failure draws inside its frame in both directions, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let failure = EmptyState(failure: String("Couldn't load"), description: Text(verbatim: "Offline")) {}
        try MoleculeDirection.expectDraws(failure, width: 280, height: 320, family: family, direction: direction)
    }

    @Test(
        "A failure's title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try MoleculeScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            EmptyState(failure: title) {}
        }
    }
}
