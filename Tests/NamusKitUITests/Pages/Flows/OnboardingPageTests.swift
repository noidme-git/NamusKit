import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The first run: the page each state opens on, the notifications prompt before and after the system asks, finishing
/// it, what each state writes (never what a page says), and its drawing in both directions and at the largest text
/// size.
@MainActor
struct OnboardingPageTests {
    /// What the pages say, which a log must never hold.
    private static let said = ["Welcome", "Private by default", "Turn on notifications"]

    @Test("Each state opens on its page; the last is the notifications prompt, in the status the system gave")
    func states() {
        let pages = OnboardingState.allCases.map { FirstRun($0).page }
        #expect(pages == [0, 1, 2, 2, 2])
        let statuses = OnboardingState.allCases.map { FirstRun($0).notifications }
        #expect(statuses == [.notDetermined, .notDetermined, .notDetermined, .denied, .authorized])
        #expect(FirstRun.pageCount == 3)
    }

    @Test("Asking shows the system's question, whose answer the prompt then shows; Settings turns it on after a no")
    func asking() {
        var firstRun = FirstRun(.permission)
        firstRun.answer(.authorized)
        #expect(firstRun.notifications == .authorized)
        var denied = FirstRun(.denied)
        denied.answer(.authorized)
        #expect(denied.notifications.allowsUse)
    }

    @Test("Finishing leaves the first run, allowed or not: the prompt never stands in the way")
    func finishing() {
        for state in OnboardingState.allCases {
            var firstRun = FirstRun(state)
            #expect(!firstRun.isComplete)
            firstRun.complete()
            #expect(firstRun.isComplete)
        }
    }

    @Test("Each state is drawn on its page, and nothing written carries what a page says", arguments: [
        (OnboardingState.welcome, 0),
        (.features, 1),
        (.permission, 2),
        (.denied, 2),
        (.allowed, 2)
    ])
    func written(state: OnboardingState, page: Int) {
        let entries = PageChecks.entries(of: NavigationStack { OnboardingPage(state: state) })
        let written = PageChecks.written(entries, in: OnboardingTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        #expect(written.contains(LogCoverageTests.Written(.debug, "page index=\(page)")))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.said)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left",
          arguments: OnboardingState.allCases)
    func draws(state: OnboardingState) throws {
        try PageChecks.expectDraws(OnboardingPage(state: state))
    }

    @Test("At the largest text size the pages still draw inside a phone's screen, in both directions",
          arguments: [OnboardingState.features, .denied])
    func largestText(state: OnboardingState) throws {
        try PageChecks.expectDraws(OnboardingPage(state: state).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: OnboardingPage(state: .welcome).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
