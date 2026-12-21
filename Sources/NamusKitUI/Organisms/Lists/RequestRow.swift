import NamusKitCore
import SwiftUI

/// A row in a list of requests between the person using the app and others: who the request is with, their picture
/// and what's been checked about them, what the request is for in the app's words, when it came, and where it stands;
/// a request received offers Accept and Decline at its side.
///
/// A tap on the row opens it, such as the person's profile. The row offers the actions the app supports where they
/// apply to the request as it stands (``RequestAction``): Accept and Decline as buttons beside a request received, and
/// every action that applies by a swipe in a list and among VoiceOver's actions. Declining asks first, in a dialog with
/// Cancel, in the same words as a ``RequestActionBar``. While the app performs an action, the row's buttons wait and
/// another tap is ignored; if it fails, the row says so under its words and offers the actions again. The picture shows
/// the person's first visible photo; a concealed one never reaches the screen, and where none is visible the picture
/// keeps the initials. A new request carries the unread dot. Where the app warns about the person, such as a name like
/// one of the person's contacts or a profile not yet checked, the warning shows under the row's words in the theme's
/// warning tone. At accessibility text sizes the picture sits above the words, which take the row's width but for the
/// room a heavy name's marks need at its sides, and Accept and Decline sit in a row under them.
///
/// ```swift
/// ForEach(requests) { request in
///     RequestRow(
///         request.profile,
///         status: request.status,
///         date: request.date,
///         detail: Text("Wants to connect"),
///         warning: request.looksLikeContact ? Text("Looks like one of your contacts") : nil,
///         isNew: request.isNew,
///         actions: [.accept, .decline, .cancel]
///     ) {
///         path.append(request.profile.id)
///     } perform: { action in
///         try await requests.perform(action, on: request.id)
///     }
/// }
/// ```
///
/// - States: received, sent, accepted, declined, expired; new or seen; with a photo, a concealed one, or none; with a
///   warning; working on an action; failed.
/// - Interactions: a tap opens it; Accept and Decline; a swipe; confirming or cancelling a decline.
///
/// VoiceOver reads the row as one button, "Unread" first where it's new, then the name and age, what's been checked,
/// the app's words, where the request stands, when it came, and the warning, with the actions that apply among its
/// actions; Accept and Decline follow as buttons of their own, which Voice Control answers to by name. It announces an
/// action that failed. The row mirrors in right-to-left languages, and shows the theme's focus ring under a keyboard.
/// Its spacing and picture size come from ``RequestRowTokens``.
///
/// It writes to the log under "ui.request-row": at info the row opened, each action tapped by its name, and a decline
/// confirmed or cancelled; at error an action that failed, by its name and the error's kind; each with the person's
/// identifier, redacted. Never the name, the words, the warning or when it came. Its picture loads write under
/// "ui.loaded-image", and its buttons under "ui.icon-button".
///
/// Don't use it for the request on a person's own profile, where the actions lead: that's a ``RequestActionBar``.
///
/// - Made of: an ``Avatar`` with its photo and presence dot, ``VerificationBadge``s, words in text roles, a
///   ``TimestampText``, a warning in the ``CaptionLabelStyle``, an ``IndicatorDot``, ``IconButton``s, swipe actions
///   and a confirmation dialog.
/// - Used by: an app's lists of requests received and sent.
public struct RequestRow: View {
    private let profile: ProfileSummary
    private let status: RequestStatus
    private let date: Date
    private let detail: Text?
    private let warning: Text?
    private let isNew: Bool
    private let actions: Set<RequestAction>
    private let sendTitle: Text?
    private let onOpen: () -> Void
    private let perform: @MainActor (RequestAction) async throws -> Void

    /// Creates a request's row.
    ///
    /// - Parameters:
    ///   - profile: Who the request is with. Its identifier is the one the row's log entries redact.
    ///   - status: Where the request stands, as the app knows it.
    ///   - date: When the request came, or was sent.
    ///   - detail: What the request is for, in the app's words, such as "Wants to connect"; none by default.
    ///   - warning: What the app warns about the person, in its words, such as "Looks like one of your contacts" or
    ///     "Profile not verified"; none by default.
    ///   - isNew: Whether the person hasn't seen it yet: it carries the unread dot. Not by default.
    ///   - actions: The actions the app supports; each shows only where it applies to the request as it stands. All
    ///     of them by default.
    ///   - sendTitle: What sending is called, in the app's words, such as "Send interest", on its swipe and among
    ///     VoiceOver's actions: the same words as its ``RequestActionBar``'s. The kit's "Send request" by default.
    ///   - onOpen: What a tap on the row opens, such as the person's profile.
    ///   - perform: How the app performs the action the person chose, once a decline is confirmed; throw to say it
    ///     failed. The row waits on it, then shows the request where the app's `status` says it stands.
    public init(
        _ profile: ProfileSummary,
        status: RequestStatus,
        date: Date,
        detail: Text? = nil,
        warning: Text? = nil,
        isNew: Bool = false,
        actions: Set<RequestAction> = Set(RequestAction.allCases),
        sendTitle: Text? = nil,
        onOpen: @escaping () -> Void,
        perform: @escaping @MainActor (RequestAction) async throws -> Void
    ) {
        self.profile = profile
        self.status = status
        self.date = date
        self.detail = detail
        self.warning = warning
        self.isNew = isNew
        self.actions = actions
        self.sendTitle = sendTitle
        self.onOpen = onOpen
        self.perform = perform
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var isConfirmingDecline = false
    @State private var work = RequestActionWork()

    /// The row.
    public var body: some View {
        let metrics = RequestRowMetrics(theme.components.requestRow, in: theme)
        let events = RequestRowEvents(log: log)
        arrangement(metrics: metrics, events: events)
            .viewAccessibility(RequestRowLook.accessibility)
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                ForEach(RequestRowLook.swipeActions(status: status, offered: actions), id: \.self) { action in
                    Button {
                        choose(action, events: events)
                    } label: {
                        Label {
                            RequestActionBarLook.title(of: action, sendTitle: sendTitle)
                        } icon: {
                            Image(systemName: action.systemImage)
                        }
                    }
                }
            }
            .confirmsDecline(isPresented: $isConfirmingDecline) {
                events.declineConfirmed(id: profile.id)
                start(.decline, events: events)
            } cancel: {
                events.declineCancelled(id: profile.id)
            }
            .onChange(of: status) {
                work.requestMoved()
            }
    }

    /// The open button with Accept and Decline at its side; at accessibility text sizes, Accept and Decline in a row
    /// under it, so the words keep the row's width.
    @ViewBuilder
    private func arrangement(metrics: RequestRowMetrics, events: RequestRowEvents) -> some View {
        let buttons = RequestRowLook.buttons(status: status, offered: actions)
        if RequestRowLook.stacksControls(in: theme) {
            VStack(alignment: .leading, spacing: metrics.spacing) {
                openButton(metrics: metrics, events: events)
                if !buttons.isEmpty {
                    HStack(spacing: metrics.spacing) {
                        actionButtons(buttons, events: events)
                    }
                }
            }
        } else {
            HStack(spacing: metrics.spacing) {
                openButton(metrics: metrics, events: events)
                actionButtons(buttons, events: events)
            }
        }
    }

    /// The row's main button, which opens it, with the actions that have no button of their own among VoiceOver's.
    private func openButton(metrics: RequestRowMetrics, events: RequestRowEvents) -> some View {
        Button {
            RequestRowLook.open(profile.id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(
            RequestRowLook.openAccessibility(
                named: RequestRowLook.namedActions(status: status, offered: actions),
                sendTitle: sendTitle
            )
        ) { (action: RequestAction) in
            choose(action, events: events)
        }
    }

    /// Accept and Decline, where they apply: they wait while the app performs an action.
    private func actionButtons(_ buttons: [RequestAction], events: RequestRowEvents) -> some View {
        ForEach(buttons, id: \.self) { action in
            IconButton(
                action.title,
                systemImage: action.systemImage,
                style: action == .accept ? .primary : .secondary
            ) {
                choose(action, events: events)
            }
            .disabled(work.isWorking)
        }
    }

    /// What choosing `action` does: nothing while the app performs one; else declining asks first and the rest go to
    /// the app at once.
    private func choose(_ action: RequestAction, events: RequestRowEvents) {
        switch RequestRowLook.choose(action, id: profile.id, work: work, events: events) {
        case .confirm: isConfirmingDecline = true
        case .run: start(action, events: events)
        case nil: break
        }
    }

    /// Performs `action` through the app, where it works on no other, waiting on it; a failure is said under the
    /// row's words and announced.
    private func start(_ action: RequestAction, events: RequestRowEvents) {
        guard work.start(action) else { return }
        Task { @MainActor in
            let went = await RequestRowLook.run(action, id: profile.id, events: events, perform: perform)
            work.end(went: went)
            if !went {
                FailureAnnouncement.announce(in: locale, through: announcer)
            }
        }
    }

    /// The picture beside the words, with the unread dot at the end; at accessibility text sizes, the picture and the
    /// dot above the words.
    private func content(metrics: RequestRowMetrics) -> some View {
        Group {
            if RequestRowLook.stacksControls(in: theme) {
                VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                    HStack(spacing: metrics.spacing) {
                        picture(metrics: metrics)
                        Spacer(minLength: 0)
                        newDot
                    }
                    words(metrics: metrics)
                }
            } else {
                HStack(spacing: metrics.spacing) {
                    picture(metrics: metrics)
                    words(metrics: metrics)
                    newDot
                }
            }
        }
        .padding(.vertical, theme.spacing.xSmall)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }

    /// The person's picture: their first visible photo, or their initials.
    private func picture(metrics: RequestRowMetrics) -> some View {
        Avatar(profile.name, colorSeed: profile.id, size: metrics.avatarSize)
            .photo(profile.firstVisiblePhoto)
            .presence(profile.presence)
            .environment(\.avatarsNamedAround, true)
    }

    /// The unread dot of a new request, read first.
    @ViewBuilder
    private var newDot: some View {
        if isNew {
            IndicatorDot()
                .viewAccessibility(RequestRowLook.newAccessibility)
        }
    }

    /// The name and when it came, over the app's words, where the request stands, the app's warning, and a failure.
    private func words(metrics: RequestRowMetrics) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            line(spacing: metrics.spacing) {
                HStack(spacing: theme.spacing.xxSmall) {
                    profile.nameAndAge
                        .textRole(.headline)
                        .lineLimit(theme.labelLineLimit)
                    ForEach(profile.verifications, id: \.self) { kind in
                        VerificationBadge(kind)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                TimestampText(date, style: .compact)
                    .textRole(.caption)
            }
            if let detail {
                detail
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let words = status.words {
                Text(words)
                    .textRole(.caption)
            }
            if let warning {
                Label {
                    warning
                } icon: {
                    Icon(systemImage: RequestRowLook.warningSymbol, coloring: .inherited)
                }
                .labelStyle(CaptionLabelStyle(tone: RequestRowLook.warningTone))
            }
            if work.hasFailed {
                Text(KitWords.couldNotDoThat)
                    .textRole(.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // Stacked, the words meet the row's sides, where the heavy name's side bearings pass a line's box.
        .textMarkRoom(RequestRowLook.stacksControls(in: theme) ? .all : .vertical)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One line of the row's words: side by side, or stacked at accessibility text sizes.
    private func line(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        return layout(content)
    }
}

#Preview("Request row") {
    let now = Date.now
    let asha = ProfileSummary(id: "1", name: "Asha", age: 29, verifications: [.photo], presence: .online)
    let ravi = ProfileSummary(id: "2", name: "Ravi", age: 31)
    ThemesPreview {
        VStack(spacing: 0) {
            RequestRow(
                asha,
                status: .received,
                date: now.addingTimeInterval(-600),
                detail: Text(verbatim: "Wants to connect"),
                warning: Text(verbatim: "Looks like one of your contacts"),
                isNew: true
            ) {} perform: { _ in }
            RequestRow(ravi, status: .sent, date: now.addingTimeInterval(-86_400)) {} perform: { _ in }
        }
        .frame(width: 360)
    }
}
