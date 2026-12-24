import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// ``EmptyState``'s failure, with its Try Again button.
@MainActor
struct EmptyStateFailureTests {
    static let english = Locale(identifier: "en_IN")

    @Test("A tap starts the retry at once and writes it; a tap while it runs does nothing and writes nothing")
    func tap() {
        let log = ComponentLog()
        let events = EmptyStateEvents(log: log.log)
        #expect(EmptyStateLook.tap(isRetrying: false, events: events))
        #expect(!EmptyStateLook.tap(isRetrying: true, events: events), "a second quick tap starts no second retry")
        #expect(log.written == [
            LogCoverageTests.Written(.info, "retryTapped"),
            LogCoverageTests.Written(.debug, "retrying isOn=true")
        ])
    }

    @Test("A retry that works runs once, writes its end, and announces nothing")
    func retryWorks() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        var runs = 0
        await EmptyStateLook.run(
            EmptyStateRetry { runs += 1 },
            events: EmptyStateEvents(log: log.log),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        #expect(runs == 1)
        #expect(heard.words.isEmpty)
        #expect(log.written == [LogCoverageTests.Written(.debug, "retrying isOn=false")])
    }

    @Test("A retry that fails again is announced as Still couldn't load, and its error written at error")
    func retryFails() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        await EmptyStateLook.run(
            EmptyStateRetry { throw FakeLoadFailure.offline },
            events: EmptyStateEvents(log: log.log),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        #expect(heard.words == ["Still couldn't load"])
        #expect(log.written == [
            LogCoverageTests.Written(.error, "retryFailed error=FakeLoadFailure.offline"),
            LogCoverageTests.Written(.debug, "retrying isOn=false")
        ])
    }

    @Test("A retry cancelled because the button went away is neither announced nor written as a failure")
    func retryCancelled() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        await EmptyStateLook.run(
            EmptyStateRetry { throw CancellationError() },
            events: EmptyStateEvents(log: log.log),
            locale: Self.english,
            announcer: Announcer { heard.announce($0) }
        )
        #expect(heard.words.isEmpty)
        #expect(log.written == [LogCoverageTests.Written(.debug, "retrying isOn=false")])
    }

    /// A retry that awaits a URL session throws `URLError(.cancelled)` when the button goes away mid-retry.
    @Test("A retry cancelled with the button's task, as a URL session reports it, is neither announced nor a failure")
    func retryCancelledByURLSession() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = EmptyStateEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let retry = Task { @MainActor in
            await EmptyStateLook.run(
                EmptyStateRetry { throw URLError(.cancelled) },
                events: events,
                locale: Self.english,
                announcer: announcer
            )
        }
        retry.cancel()
        await retry.value
        #expect(heard.words.isEmpty)
        #expect(log.written == [LogCoverageTests.Written(.debug, "retrying isOn=false")])
    }

    @Test("A failure is an empty state with actions, which its log calls a failure")
    func summary() {
        let failure = EmptyState(failure: String("Couldn't load"), description: Text(verbatim: "Offline")) {}
        let summary = failure.summary(holdsActions: false)
        #expect(summary == EmptyStateSummary(isFailure: true, hasDescription: true, hasActions: true), "its retry")
        #expect(summary.kind == "failure")
        #expect(EmptyState(String("Nothing here"), systemImage: "tray").summary(holdsActions: false).kind == "empty")
    }

    @Test("While it retries, VoiceOver hears the button In progress; at rest, its title alone")
    func words() {
        #expect(AccessibilityWords(EmptyStateLook.retryAccessibility(isRetrying: true)).value == "In progress")
        #expect(EmptyStateLook.retryAccessibility(isRetrying: false).value == nil)
        #expect(EmptyStateLook.retryAccessibility(isRetrying: false).label == .own)
        #expect(BuiltStrings.string(KitWords.tryAgain, in: Self.english) == "Try Again")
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
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let failure = EmptyState(failure: String("Couldn't load"), description: Text(verbatim: "Offline")) {}
        try ComponentDirection.expectDraws(failure, width: 280, height: 320, family: family, direction: direction)
    }

    @Test(
        "A failure's title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            EmptyState(failure: title) {}
        }
    }
}
