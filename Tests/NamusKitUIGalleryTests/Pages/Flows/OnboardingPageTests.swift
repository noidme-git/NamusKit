import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The first run: the page each state opens on, the notifications prompt before and after the system asks, what the
/// last page offers for each answer, finishing it, what each state writes (never what a page says), and its drawing in
/// both directions and at the largest text size.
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

    @Test(
        "Before the system asks, the last page offers nothing past the prompt's Continue; then Get Started or Continue",
        arguments: [
            (OnboardingState.welcome, nil as String?),
            (.features, nil),
            (.permission, nil),
            (.denied, "Continue"),
            (.allowed, "Get Started")
        ]
    )
    func finishTitle(state: OnboardingState, title: String?) {
        #expect(FirstRun(state).finishTitle == title)
    }

    @Test("Continue asks the sample's system, which allows; Open Settings after a no turns them on; then Get Started")
    func asking() {
        var asked = FirstRun(.permission)
        asked.askForNotifications()
        #expect(asked.notifications == .authorized)
        #expect(asked.finishTitle == "Get Started")
        var turnedOn = FirstRun(.denied)
        turnedOn.turnOnNotificationsInSettings()
        #expect(turnedOn.notifications == .authorized)
        #expect(turnedOn.finishTitle == "Get Started")
    }

    @Test("Nothing finishes the first run before the system has asked; once it has, finishing leaves, allowed or not")
    func finishing() {
        for state in [OnboardingState.welcome, .features, .permission] {
            var unasked = FirstRun(state)
            unasked.complete()
            #expect(!unasked.isComplete, "\(state)")
        }
        for state in [OnboardingState.denied, .allowed] {
            var answered = FirstRun(state)
            #expect(!answered.isComplete)
            answered.complete()
            #expect(answered.isComplete, "\(state)")
        }
        #expect(FirstRun(.denied).notifications == .denied, "a no still finishes, without notifications")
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
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        #expect(written.contains(Written(.debug, "page index=\(page)")))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.said)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left",
          arguments: OnboardingState.allCases)
    func draws(state: OnboardingState) throws {
        try PhoneScreen.expectDraws(OnboardingPage(state: state))
    }

    @Test("At the largest text size the pages still draw inside a phone's screen, in both directions",
          arguments: [OnboardingState.features, .denied])
    func largestText(state: OnboardingState) throws {
        try PhoneScreen.expectDraws(OnboardingPage(state: state).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: OnboardingPage(state: .welcome).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
