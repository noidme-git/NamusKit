import NamusKitCore
import SwiftUI

/// A row in a list of requests between the person using the app and others: who the request is with, their picture
/// and what's been checked about them, what the request is for in the app's words, when it came, and where it stands;
/// a request received offers Accept and Decline at its side.
///
/// A tap on the row opens it, such as the person's profile. The row offers the actions the app supports where they
/// apply to the request as it stands (``RequestAction``): Accept and Decline as buttons beside a request received, and
/// every action that applies by a swipe in a list and among VoiceOver's actions. Declining asks first, in a dialog with
/// Cancel, in the same words as a ``RequestActionBar``. The picture shows the person's first photo only where it's
/// visible; a concealed one never reaches the screen, and the picture keeps the initials. A new request carries the
/// unread dot. At accessibility text sizes each line's parts stack.
///
/// ```swift
/// ForEach(requests) { request in
///     RequestRow(
///         request.profile,
///         status: request.status,
///         date: request.date,
///         detail: Text("Wants to connect"),
///         isNew: request.isNew,
///         actions: [.accept, .decline, .withdraw]
///     ) {
///         path.append(request.profile.id)
///     } perform: { action in
///         requests.perform(action, on: request.id)
///     }
/// }
/// ```
///
/// - States: received, sent, accepted, declined, expired; new or seen; with a photo, a concealed one, or none.
/// - Interactions: a tap opens it; Accept and Decline; a swipe; confirming or cancelling a decline.
///
/// VoiceOver reads the row as one button, "Unread" first where it's new, then the name and age, what's been checked,
/// the app's words, where the request stands and when it came, with the actions that apply among its actions; Accept
/// and Decline follow as buttons of their own, which Voice Control answers to by name. The row mirrors in
/// right-to-left languages, and shows the theme's focus ring under a keyboard. Its spacing and picture size come from
/// ``RequestRowTokens``.
///
/// It writes to the log under "ui.request-row": at info the row opened, each action tapped by its name, and a decline
/// confirmed or cancelled, each with the request's identifier redacted. Never the name, the words or when it came.
/// Its picture loads write under "ui.loaded-image", and its buttons under "ui.icon-button".
///
/// Don't use it for the request on a person's own profile, where the actions lead: that's a ``RequestActionBar``.
///
/// - Made of: an ``Avatar`` with its photo and presence dot, ``VerificationBadge``s, words in text roles, a
///   ``TimestampText``, an ``IndicatorDot``, ``IconButton``s, swipe actions and a confirmation dialog.
/// - Used by: an app's lists of requests received and sent.
public struct RequestRow: View {
    private let profile: ProfileSummary
    private let status: RequestStatus
    private let date: Date
    private let detail: Text?
    private let isNew: Bool
    private let actions: Set<RequestAction>
    private let onOpen: () -> Void
    private let perform: (RequestAction) -> Void

    /// Creates a request's row.
    ///
    /// - Parameters:
    ///   - profile: Who the request is with. Its identifier is the one the row's log entries redact.
    ///   - status: Where the request stands, as the app knows it.
    ///   - date: When the request came, or was sent.
    ///   - detail: What the request is for, in the app's words, such as "Wants to connect"; none by default.
    ///   - isNew: Whether the person hasn't seen it yet: it carries the unread dot. Not by default.
    ///   - actions: The actions the app supports; each shows only where it applies to the request as it stands. All
    ///     of them by default.
    ///   - onOpen: What a tap on the row opens, such as the person's profile.
    ///   - perform: How the app performs the action the person chose, once a decline is confirmed.
    public init(
        _ profile: ProfileSummary,
        status: RequestStatus,
        date: Date,
        detail: Text? = nil,
        isNew: Bool = false,
        actions: Set<RequestAction> = Set(RequestAction.allCases),
        onOpen: @escaping () -> Void,
        perform: @escaping (RequestAction) -> Void
    ) {
        self.profile = profile
        self.status = status
        self.date = date
        self.detail = detail
        self.isNew = isNew
        self.actions = actions
        self.onOpen = onOpen
        self.perform = perform
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isConfirmingDecline = false

    /// The row.
    public var body: some View {
        let metrics = RequestRowMetrics(theme.components.requestRow, in: theme)
        let events = RequestRowEvents(log: log)
        let buttons = RequestRowLook.buttons(status: status, offered: actions)
        HStack(spacing: metrics.spacing) {
            Button {
                RequestRowLook.open(profile.id, events: events, onOpen: onOpen)
            } label: {
                content(metrics: metrics)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(
                RequestRowLook.openAccessibility(named: RequestRowLook.namedActions(status: status, offered: actions))
            ) { (action: RequestAction) in
                choose(action, events: events)
            }
            ForEach(buttons, id: \.self) { action in
                IconButton(
                    action.title,
                    systemImage: action.systemImage,
                    style: action == .accept ? .primary : .secondary
                ) {
                    choose(action, events: events)
                }
            }
        }
        .viewAccessibility(RequestRowLook.accessibility)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            ForEach(RequestRowLook.swipeActions(status: status, offered: actions), id: \.self) { action in
                Button {
                    choose(action, events: events)
                } label: {
                    Label {
                        Text(action.title)
                    } icon: {
                        Image(systemName: action.systemImage)
                    }
                }
            }
        }
        .confirmsDecline(isPresented: $isConfirmingDecline) {
            events.declineConfirmed(id: profile.id)
            perform(.decline)
        } cancel: {
            events.declineCancelled(id: profile.id)
        }
    }

    /// What choosing `action` does: declining asks first; the rest go to the app at once.
    private func choose(_ action: RequestAction, events: RequestRowEvents) {
        switch RequestRowLook.choose(action, id: profile.id, events: events) {
        case .confirm: isConfirmingDecline = true
        case .run: perform(action)
        }
    }

    /// The picture, then the name and when it came, over the app's words and where the request stands.
    private func content(metrics: RequestRowMetrics) -> some View {
        HStack(spacing: metrics.spacing) {
            Avatar(profile.name, colorSeed: profile.id, size: metrics.avatarSize)
                .photo(profile.firstVisiblePhoto)
                .presence(profile.presence)
                .environment(\.avatarsNamedAround, true)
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
            }
            .textMarkRoom(.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
            if isNew {
                IndicatorDot()
                    .viewAccessibility(RequestRowLook.newAccessibility)
            }
        }
        .padding(.vertical, theme.spacing.xSmall)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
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
                isNew: true
            ) {} perform: { _ in }
            RequestRow(ravi, status: .sent, date: now.addingTimeInterval(-86_400)) {} perform: { _ in }
        }
        .frame(width: 360)
    }
}
