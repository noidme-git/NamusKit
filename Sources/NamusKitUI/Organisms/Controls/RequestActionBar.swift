import NamusKitCore
import SwiftUI

/// The bar along the bottom of a person's profile with what can be done about a request between them and the person
/// using the app: send one, accept or decline one received, withdraw one sent or remind the other person of it; and,
/// where the app keeps a list of saved profiles, a toggle that saves this one.
///
/// The app passes where the request stands, the actions it supports and how it performs them; the bar offers each
/// action only where it applies to the request as it stands, the main one in the bar's primary button. Declining asks
/// first, in a dialog with Cancel. While the app performs an action, that action's button waits with a spinner and the
/// others go; if it fails, the bar says so and offers the actions again, the request standing where the app says. The
/// app's work runs to its end even where the bar goes first, as when the person leaves the profile, and the bar tells
/// how it went only while it's there. Once the request is accepted or declined, the bar says so, with no buttons.
/// Where the app gives when a request that waits for an answer runs out, the time left shows beside where it stands.
///
/// ```swift
/// .safeAreaInset(edge: .bottom) {
///     RequestActionBar(
///         status: status,
///         actions: [.send, .accept, .decline, .cancel],
///         expiresAt: request?.expiresAt,
///         isSaved: $isSaved
///     ) { action in
///         try await requests.perform(action, with: profile.id)
///     }
/// }
/// ```
///
/// - States: no request, sent, received, accepted, declined, expired; working on an action; failed; saved or not.
/// - Interactions: a tap on an action; confirming or cancelling a decline; the save toggle.
///
/// VoiceOver reads the summary first, where the request stands, its time left, a failure and the save toggle, each an
/// element of its own, then the actions, as buttons named for what they do; it announces each change of where the
/// request stands, a request withdrawn and a reminder sent, which change none of its words, and an action that failed.
/// A tap while the app performs an action is ignored. The buttons show the theme's focus ring under a keyboard, as an
/// ``ActionBar``'s do, and the bar mirrors in right-to-left languages; at accessibility text sizes the summary sits
/// above the buttons. The space between the summary's parts comes from ``RequestActionBarTokens``; the bar's own from
/// ``ActionBarTokens``. An action that went through plays the theme's success haptic, and one that failed its warning.
///
/// It writes to the log under "ui.request-action-bar": at info each tap on an action, by its name, and a decline
/// confirmed or cancelled; at debug where the request stands, as the bar appears and as it changes; at error an
/// action that failed, by its name and the error's kind. Never who the request is with. Its buttons also write under
/// "ui.action-bar", and its toggle under "ui.symbol-toggle".
///
/// Don't put other actions in it, such as blocking or reporting: those belong in the profile's menu.
///
/// - Made of: an ``ActionBar``, the request's words in text roles, a ``CountdownText``, a toggle in the
///   ``SymbolToggleStyle``, a confirmation dialog, and the theme's haptics.
/// - Used by: an app's profile screens, for requests to connect, to be introduced, or to see photos or details.
public struct RequestActionBar: View {
    private let status: RequestStatus
    private let actions: Set<RequestAction>
    private let sendTitle: Text?
    private let expiresAt: Date?
    private let isSaved: Binding<Bool>?
    private let saveTitle: Text?
    private let saveSystemImage: String
    private let perform: @MainActor (RequestAction) async throws -> Void

    /// Creates a request's action bar.
    ///
    /// - Parameters:
    ///   - status: Where the request stands, as the app knows it.
    ///   - actions: The actions the app supports; each shows only where it applies to the request as it stands. All
    ///     of them by default.
    ///   - sendTitle: What the send button says, in the app's words, such as "Send interest"; the kit's "Send
    ///     request" by default.
    ///   - expiresAt: When a request that waits for an answer runs out, if it does: the time left shows until then.
    ///   - isSaved: Whether the person saved the profile for later, where the app keeps a list of saved profiles: a
    ///     toggle in the summary changes it. No toggle by default.
    ///   - saveTitle: What the save toggle is called, in the app's words, such as "Shortlist": what VoiceOver reads for
    ///     it and Voice Control answers to. The bar's "Save" by default.
    ///   - saveSystemImage: The symbol the save toggle shows, filled while the profile is saved; a bookmark by default.
    ///   - perform: How the app performs the action the person chose; throw to say it failed, or `CancellationError`
    ///     where the app stopped it itself, which isn't a failure. The bar waits on it, then shows the request where
    ///     the app's `status` says it stands.
    public init(
        status: RequestStatus,
        actions: Set<RequestAction> = Set(RequestAction.allCases),
        sendTitle: Text? = nil,
        expiresAt: Date? = nil,
        isSaved: Binding<Bool>? = nil,
        saveTitle: Text? = nil,
        saveSystemImage: String = "bookmark",
        perform: @escaping @MainActor (RequestAction) async throws -> Void
    ) {
        self.status = status
        self.actions = actions
        self.sendTitle = sendTitle
        self.expiresAt = expiresAt
        self.isSaved = isSaved
        self.saveTitle = saveTitle
        self.saveSystemImage = saveSystemImage
        self.perform = perform
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var work = RequestActionWork()
    /// The app's work on the action under way, or ended and not yet told.
    @State private var running: Task<AwaitedWork.Ending, Never>?
    @State private var isConfirmingDecline = false
    @State private var completions = 0
    @State private var failures = 0

    /// The bar.
    public var body: some View {
        let events = RequestActionBarEvents(log: log)
        bar(events: events)
            .confirmsDecline(isPresented: $isConfirmingDecline) {
                events.declineConfirmed()
                start(.decline, events: events)
            } cancel: {
                events.declineCancelled()
            }
            .onOutcome(of: $running, perform: ended)
            .haptic(.success, trigger: completions)
            .haptic(.warning, trigger: failures)
            .onAppear {
                events.status(status)
            }
            .onChange(of: status) { _, status in
                work.requestMoved()
                RequestActionBarLook.statusChanged(status, events: events, locale: locale, announcer: announcer)
            }
    }

    /// The action bar with the buttons that apply, or, where none do, the summary alone on the bar's surface.
    @ViewBuilder
    private func bar(events: RequestActionBarEvents) -> some View {
        let buttons = RequestActionBarLook.buttons(status: status, offered: actions, working: work.working)
        let hasSummary = RequestActionBarLook.hasSummary(
            status: status,
            expiresAt: expiresAt,
            savesProfile: isSaved != nil,
            hasFailed: work.hasFailed
        )
        if let primary = buttons.primary {
            let primaryAction = barAction(primary, events: events)
            let secondaryAction = buttons.secondary.map { barAction($0, events: events) }
            if hasSummary {
                ActionBar(
                    isLoading: work.isWorking,
                    primary: primaryAction,
                    secondary: secondaryAction,
                    summaryAccessibility: RequestActionBarLook.summaryAccessibility
                ) {
                    summary
                }
            } else {
                ActionBar(isLoading: work.isWorking, primary: primaryAction, secondary: secondaryAction)
            }
        } else {
            let metrics = ActionBarMetrics(theme.components.actionBar, in: theme)
            summary
                .viewAccessibility(RequestActionBarLook.summaryAccessibility)
                .padding(.vertical, metrics.padding.vertical)
                .padding(.horizontal, metrics.padding.horizontal)
                .frame(maxWidth: .infinity)
                .surface(.bar, extendingInto: .bottom)
        }
    }

    /// Where the request stands, its time left, a failure and the save toggle.
    private var summary: some View {
        let metrics = RequestActionBarMetrics(theme.components.requestActionBar, in: theme)
        return HStack(spacing: metrics.spacing) {
            VStack(alignment: .leading, spacing: metrics.spacing) {
                if let words = status.words {
                    Text(words)
                        .textRole(.emphasis)
                }
                if let expiresAt, RequestActionBarLook.showsTimeLeft(status) {
                    CountdownText(until: expiresAt, endedText: Text(RequestStatus.expiredWords))
                }
                if work.hasFailed {
                    Text(KitWords.couldNotDoThat)
                        .textRole(.danger)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let isSaved {
                Toggle(isOn: isSaved) {
                    RequestActionBarLook.saveLabel(saveTitle)
                }
                .toggleStyle(.symbol(saveSystemImage))
            }
        }
    }

    /// The bar's button for `action`: declining asks first; the rest start at once.
    private func barAction(_ action: RequestAction, events: RequestActionBarEvents) -> BarAction {
        BarAction(RequestActionBarLook.title(of: action, sendTitle: sendTitle)) {
            switch RequestActionBarLook.tap(action, events: events) {
            case .confirm: isConfirmingDecline = true
            case .run: start(action, events: events)
            }
        }
    }

    /// Performs `action` through the app, where it works on no other: to its end, whatever becomes of the bar
    /// (``AwaitedWork/start(_:)``).
    private func start(_ action: RequestAction, events: RequestActionBarEvents) {
        guard work.start(action) else { return }
        running = AwaitedWork.start { [perform] in
            await RequestActionBarLook.run(action, events: events, perform: perform)
        }
    }

    /// The action under way ended as `ending`, told while the bar is there: it offers the actions again, and says how
    /// it went.
    private func ended(_ ending: AwaitedWork.Ending) {
        guard let action = work.working else { return }
        work.end(went: ending != .failed)
        switch ending {
        case .went:
            completions += 1
            RequestActionBarLook.announceDone(action, locale: locale, announcer: announcer)
        case .failed:
            failures += 1
            FailureAnnouncement.announce(in: locale, through: announcer)
        case .cancelled:
            break
        }
    }
}

#Preview("Request action bar") {
    ThemesPreview {
        VStack(spacing: 12) {
            RequestActionBar(status: .notSent, isSaved: .constant(true)) { _ in }
            RequestActionBar(status: .received, expiresAt: .now.addingTimeInterval(86_400)) { _ in }
            RequestActionBar(status: .sent) { _ in }
            RequestActionBar(status: .accepted) { _ in }
        }
        .frame(width: 360)
    }
}
