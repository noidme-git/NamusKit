import NamusKitUI
import SwiftUI

/// The states the first run is shown in: its welcome; what the app does; the notifications prompt before the system
/// asks; the prompt once the person said no; and once they allowed.
enum OnboardingState: PageState {
    case welcome
    case features
    case permission
    case denied
    case allowed

    static let gallery = OnboardingState.welcome
}

/// The first run as the page keeps it: the page that shows, what the person allowed of notifications, and whether
/// they finished; and what the last page offers for each answer. Its asking stands for the system's question, which
/// the sample's system answers by allowing, and for Settings, where the person turns notifications on after a no.
struct FirstRun: Equatable {
    /// How many pages there are: the welcome, what the app does, and the notifications prompt, last.
    static let pageCount = 3

    /// The page that shows, from 0.
    var page: Int
    /// What the person allowed of notifications, as the system last said.
    private(set) var notifications = PermissionStatus.notDetermined
    /// Whether the person finished the first run.
    private(set) var isComplete = false

    /// The first run in `state`.
    init(_ state: OnboardingState) {
        switch state {
        case .welcome:
            page = 0
        case .features:
            page = 1
        case .permission:
            page = Self.pageCount - 1
        case .denied:
            page = Self.pageCount - 1
            notifications = .denied
        case .allowed:
            page = Self.pageCount - 1
            notifications = .authorized
        }
    }

    /// The title of the last page's own action, which finishes the first run. None before the system has asked: the
    /// prompt's Continue, which shows the system's question, is then the screen's one action, so nothing leaves the
    /// screen without that question. "Get Started" once notifications are allowed, and "Continue" once the person said
    /// no, as the first run goes on either way.
    var finishTitle: String? {
        switch notifications {
        case .notDetermined: nil
        case .authorized, .limited: "Get Started"
        case .denied, .restricted: "Continue"
        }
    }

    /// Asks for notifications, as the prompt's Continue does: the sample's system shows its question, and allows them.
    mutating func askForNotifications() {
        notifications = .authorized
    }

    /// What the prompt's Open Settings stands for after a no: the person turns notifications on in Settings.
    mutating func turnOnNotificationsInSettings() {
        notifications = .authorized
    }

    /// Finishes the first run once the system has answered, allowed or not; before it has, nothing does.
    mutating func complete() {
        guard notifications != .notDetermined else { return }
        isComplete = true
    }
}

/// The first run: a welcome, what the app does, then a prompt to turn on notifications, whose one action goes on to
/// the system's own question; the person answers there, and the first run goes on whatever they answer. Once they
/// finish, the chats take its place.
///
/// It fills the onboarding template with two pages of the app's words, the second of ``FeatureRow``s, and a
/// ``PermissionPrompt`` as the final page, whose Continue asks the sample's system, which allows, and whose Open
/// Settings, after a no, stands for turning notifications on in Settings. The bar is an ``ActionBar`` with Continue
/// and Skip on the first pages, Skip going to the prompt. On the last page it offers ``FirstRun/finishTitle``: nothing
/// before the system has asked, as a screen before the system's question offers only the way to it; then "Get
/// Started" once notifications are allowed, or "Continue" after a no.
struct OnboardingPage: View {
    @State private var firstRun: FirstRun

    /// The first run in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: OnboardingState) {
        _firstRun = State(initialValue: FirstRun(state))
    }

    var body: some View {
        if firstRun.isComplete {
            InboxPage(state: .gallery)
        } else {
            OnboardingTemplate(page: $firstRun.page) {
                OnboardingWelcome()
                OnboardingFeatures()
            } finalPage: { _ in
                PermissionPrompt(
                    Text(verbatim: "Turn on notifications"),
                    systemImage: "bell.badge.fill",
                    status: firstRun.notifications
                ) {
                    FeatureRow(
                        String("Know when a message arrives"),
                        detail: Text(verbatim: "See who it's from, even while your phone is locked."),
                        systemImage: "message.fill"
                    )
                    FeatureRow(
                        String("Hear when someone calls"),
                        detail: Text(verbatim: "Your phone rings even when the app is closed."),
                        systemImage: "phone.fill",
                        tone: .success
                    )
                } request: {
                    firstRun.askForNotifications()
                } openSettings: {
                    firstRun.turnOnNotificationsInSettings()
                }
            } bar: { onboarding in
                if !onboarding.isLast {
                    ActionBar(
                        primary: BarAction(String("Continue")) {
                            onboarding.next()
                        },
                        secondary: BarAction(String("Skip")) {
                            onboarding.skip()
                        }
                    )
                } else if let title = firstRun.finishTitle {
                    ActionBar(primary: BarAction(title) {
                        onboarding.next()
                    })
                }
            } complete: {
                firstRun.complete()
            }
        }
    }
}

/// The first page: what the app is for.
private struct OnboardingWelcome: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.large) {
            IconTile(Icon(systemImage: "bubble.left.and.bubble.right.fill", textStyle: .largeTitle), fill: .accent)
            Text(verbatim: "Welcome")
                .textRole(.display)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            Text(verbatim: "Message and call the people you care about, on Wi-Fi or mobile data, wherever they are.")
                .textRole(.secondary)
        }
        .multilineTextAlignment(.center)
    }
}

/// The second page: what the app does, a row each.
private struct OnboardingFeatures: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            Text(verbatim: "What you can do")
                .textRole(.title)
                .viewAccessibility(ViewAccessibility(traits: .isHeader))
            FeatureRow(
                String("Private by default"),
                detail: Text(verbatim: "Only the people in a chat can read what's sent in it."),
                systemImage: "lock.fill"
            )
            FeatureRow(
                String("Calls that hold on"),
                detail: Text(verbatim: "Voice and video keep going on a weak connection."),
                systemImage: "phone.fill",
                tone: .success
            )
            FeatureRow(
                String("Groups for every plan"),
                detail: Text(verbatim: "Family, friends and neighbours, each in a chat of their own."),
                systemImage: "person.3.fill",
                tone: .warning
            )
        }
    }
}

#Preview("Onboarding") {
    PagePreview(.onboarding) { (state: OnboardingState) in
        OnboardingPage(state: state)
    }
}
