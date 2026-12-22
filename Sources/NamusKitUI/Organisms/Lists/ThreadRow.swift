import NamusKitCore
import SwiftUI

/// One conversation in a list of them, such as a chat, a match, a seller's thread or a request: the other person's or
/// the group's picture, its name and when the last item came, and under them the last item, a draft, or what the
/// other person is composing, with the conversation's marks.
///
/// The row draws the app's ``ThreadSummary``. The picture loads through the app's image loader, as an avatar's
/// `photo(_:)` does, with initials until it arrives, and a dot while the other person is online. After the name come
/// the marks the app gives: what was checked about the other person, each kind once, and one status, such as "Top
/// rated", whose words, then its symbol, give way on a narrow line before the name is cut short. The last item shows
/// its delivery mark where the person sent it, who wrote it where the app names them, and its words, or the symbol
/// and word for what it is, such as "Photo"; a draft shows as "Draft: …", and "typing…" or "recording audio…" shows
/// in place of either while the other person composes. A muted conversation shows a crossed-out bell and its count in
/// quieter colours, a pinned one a pin, a mention an "@"; the time and the count show in the accent while anything is
/// unread, and a dot while the person marked it unread with nothing new.
///
/// A tap opens the conversation. The actions the app offers, ``ThreadAction``s, show where they apply to it as it is:
/// in a list, reading and pinning behind the leading edge and archiving, muting and deleting behind the trailing one,
/// a full swipe running the first of each, though never Delete; every one in its menu, which shows the app's `peek`
/// of the conversation where it gives one; and among VoiceOver's actions. The row runs Delete as soon as it's
/// chosen, so the app asks first or offers to undo it, in its `perform`.
///
/// ```swift
/// ThreadRow(thread, actions: Set(ThreadAction.allCases)) {
///     open(thread)
/// } perform: { action in
///     inbox.apply(action, to: thread.id)
/// } peek: {
///     RecentMessages(thread.id)
/// }
/// ```
///
/// - States: unread, with a count or marked; muted; pinned; a mention; composing; a draft; a group, its last item's
///   author named; a last item the person sent, with its delivery mark; checks and a status after the name; empty.
/// - Interactions: a tap opens it; a swipe in a list, the menu, or VoiceOver's actions run the app's actions.
///
/// VoiceOver reads the row as one button: how many are unread first, then the name and the marks after it, such as
/// "Asha Rao, Phone verified, Top rated", whichever of them show, the time in words, the last item, with what kind it
/// is and its delivery mark after its words, such as "You: Photo, At the beach, Read", its marks by name, "Muted",
/// "Pinned", "Mentions you", and "Online" last, with its actions by name; Voice Control answers to the conversation's
/// name. The row shows the theme's focus ring under a keyboard, takes taps across its whole width, at least the
/// theme's row height tall, and every part starts at the leading edge, so it mirrors in right-to-left languages; at
/// accessibility text sizes the marks after the name move under it, the time under them, and the conversation's
/// marks under the last item. Its spacing and its picture's size come from ``ThreadRowTokens``.
///
/// It writes to the log under "ui.thread-row", at info: a person opening it, with its identifier redacted, an action
/// chosen by a swipe or by name, with its kind and which, and one chosen from the menu, with its kind. Never its
/// name, its words, or who it's with. Its picture writes its own loads, under "ui.loaded-image".
///
/// While its list selects rows, give it `selectableRow(isSelecting:isSelected:)` and no actions, so a tap ticks it.
/// Don't use it for an entry in a list of what happened: that's a ``NotificationRow``; or for a call: that's a
/// ``CallRow``.
///
/// - Made of: an ``Avatar`` with its `photo(_:)` and `presence(_:)`; the name in a text role, ``VerificationBadge``s
///   and a highlight after the name, and a ``TimestampText``; a ``DeliveryMark``, an ``Icon`` for the kind of content
///   and a ``DurationText``; ``Icon``s for its marks, a ``Badge`` for the count and the mention, and an
///   ``IndicatorDot``, with a ``TextMarkRoom``, as one button in the kit's mark style.
/// - Used by: an app's lists of conversations, matches, sellers' threads and requests.
public struct ThreadRow<Peek: View>: View {
    private let thread: ThreadSummary
    private let actions: Set<ThreadAction>
    private let onOpen: () -> Void
    private let perform: (ThreadAction) -> Void
    private let peek: Peek
    private let hasPeek: Bool

    /// Creates a conversation's row with actions, whose menu shows a peek of it above them.
    ///
    /// - Parameters:
    ///   - thread: What the row shows.
    ///   - actions: What a person may do to the conversation from its row. Each shows where it applies to the
    ///     conversation as it is.
    ///   - onOpen: What a tap does: open the conversation.
    ///   - perform: What each action does, with the action the person chose. Delete runs as soon as it's chosen, so
    ///     the app asks first or offers to undo it.
    ///   - peek: What the menu shows above its actions, such as the conversation's latest items.
    public init(
        _ thread: ThreadSummary,
        actions: Set<ThreadAction>,
        onOpen: @escaping () -> Void,
        perform: @escaping (ThreadAction) -> Void,
        @ViewBuilder peek: () -> Peek
    ) {
        self.thread = thread
        self.actions = actions
        self.onOpen = onOpen
        self.perform = perform
        self.peek = peek()
        hasPeek = true
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row. Its menu is always attached, empty while no action applies, which shows no menu, so the row keeps its
    /// identity, and its picture its photo, as its actions come and go with its state.
    public var body: some View {
        let metrics = ThreadRowMetrics(theme.components.threadRow, in: theme)
        let events = ThreadRowEvents(log: log)
        let placement = ThreadRowLook.placement(actions, for: thread)
        let row = Button {
            ThreadRowLook.open(thread.id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(
            ThreadRowLook.accessibility(title: thread.title, actions: placement.menu)
        ) { (action: ThreadAction) in
            ThreadRowLook.perform(action, from: .action, events: events, perform: perform)
        }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            ForEach(placement.leading, id: \.self) { action in
                button(action, from: .swipe, events: events)
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: placement.allowsFullTrailingSwipe) {
            ForEach(placement.trailing, id: \.self) { action in
                button(action, from: .swipe, events: events)
            }
        }
        if hasPeek {
            row.contextMenu {
                menu(placement.menu, events: events)
            } preview: {
                peek
            }
        } else {
            row.contextMenu {
                menu(placement.menu, events: events)
            }
        }
    }

    /// The menu's buttons, one for each action shown, in order.
    private func menu(_ actions: [ThreadAction], events: ThreadRowEvents) -> some View {
        ForEach(actions, id: \.self) { action in
            button(action, from: .menu, events: events)
        }
    }

    /// The button that runs `action`, chosen from `source`: its name and symbol, deleting in the destructive role.
    private func button(
        _ action: ThreadAction,
        from source: ThreadRowLook.Source,
        events: ThreadRowEvents
    ) -> some View {
        Button(role: action == .delete ? .destructive : nil) {
            ThreadRowLook.perform(action, from: source, events: events, perform: perform)
        } label: {
            Label {
                Text(action.title)
            } icon: {
                Image(systemName: action.systemImage)
            }
        }
    }

    /// The picture, then the name and the time over the last item and the marks.
    private func content(metrics: ThreadRowMetrics) -> some View {
        HStack(spacing: metrics.spacing) {
            Avatar(thread.title, colorSeed: thread.colorSeed, size: metrics.avatarSize)
                .photo(thread.image)
                .presence(thread.avatarPresence)
                .environment(\.avatarsNamedAround, true)
                .viewAccessibility(ThreadRowLook.leadingAccessibility)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                line(spacing: metrics.spacing) {
                    name
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let date = thread.lastItem?.date {
                        time(date)
                    }
                }
                line(spacing: metrics.spacing) {
                    preview
                        .frame(maxWidth: .infinity, alignment: .leading)
                    marks
                }
            }
            .textMarkRoom(.vertical)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, theme.spacing.xSmall)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }

    /// The name, with the marks after it: what was checked and the status, which give way before the name is cut
    /// short; under it at accessibility text sizes.
    private var name: some View {
        line(spacing: theme.spacing.xxSmall) {
            Text(verbatim: thread.title)
                .textRole(.headline)
                .lineLimit(theme.labelLineLimit)
                .layoutPriority(1)
            NameMarks(thread.verifications, highlight: thread.highlight)
        }
    }

    /// One line of the row's words: side by side, or stacked at accessibility text sizes, as every such line is.
    private func line(spacing: CGFloat, @ViewBuilder content: () -> some View) -> some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: spacing,
            stackedSpacing: theme.spacing.xxSmall
        )
        return layout(content)
    }

    /// When the last item came, in the accent while anything is unread.
    @ViewBuilder
    private func time(_ date: Date) -> some View {
        if thread.isUnread {
            TimestampText(date, style: .compact)
                .foregroundStyle(theme.palette[.accent].text)
                .textRole(.caption)
        } else {
            TimestampText(date, style: .compact)
                .textRole(.caption)
        }
    }

    /// The second line: what the other person is composing, the draft, or the last item.
    @ViewBuilder
    private var preview: some View {
        let lines = theme.stacksContent ? nil : 2
        switch ThreadRowLook.preview(of: thread) {
        case .composing(let kind):
            Text(ThreadRowLook.composingWords(kind))
                .foregroundStyle(theme.palette[.accent].text)
                .textRole(.secondary)
                .lineLimit(lines)
        case .draft(let draft):
            ThreadRowLook.draft(draft)
                .textRole(.secondary)
                .lineLimit(lines)
        case .item(let item):
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xxSmall) {
                if let status = item.status {
                    DeliveryMark(status)
                }
                if let symbol = item.kind.systemImage {
                    Icon(systemImage: symbol, coloring: .inherited)
                }
                words(of: item)
                    .lineLimit(lines)
                if item.excerpt == nil, let length = item.kind.length {
                    DurationText(length)
                }
            }
            .textRole(.secondary)
            .viewAccessibility(ThreadRowLook.itemAccessibility(item))
        case .nothing:
            EmptyView()
        }
    }

    /// The last item's words, or the word for what it is, after its author where the app names them.
    private func words(of item: ThreadSummary.LastItem) -> Text {
        let words = item.excerpt ?? item.kind.shownWords
        guard let author = item.author else { return words }
        return ThreadRowLook.authored(author, words)
    }

    /// The conversation's marks: muted, pinned, a mention, and the count, or a dot where the person marked it unread.
    private var marks: some View {
        HStack(spacing: theme.spacing.xxSmall) {
            if thread.isMuted {
                Icon(systemImage: "bell.slash.fill")
                    .viewAccessibility(ThreadRowLook.mutedAccessibility)
            }
            if thread.isPinned {
                Icon(systemImage: "pin.fill")
                    .viewAccessibility(ThreadRowLook.pinnedAccessibility)
            }
            if thread.mentionsYou {
                Badge(systemImage: "at")
                    .viewAccessibility(ThreadRowLook.mentionAccessibility)
            }
            if let unread = ThreadRowLook.unreadAccessibility(thread) {
                Group {
                    if thread.shownUnreadCount > 0 {
                        Badge(count: thread.shownUnreadCount)
                            .badgeProminence(thread.isMuted ? .decreased : .standard)
                    } else {
                        IndicatorDot()
                    }
                }
                .viewAccessibility(unread)
            }
        }
    }
}

extension ThreadRow where Peek == EmptyView {
    /// Creates a conversation's row that only opens it, with no actions, such as in a list that selects rows.
    ///
    /// - Parameters:
    ///   - thread: What the row shows.
    ///   - onOpen: What a tap does: open the conversation.
    public init(_ thread: ThreadSummary, onOpen: @escaping () -> Void) {
        self.init(thread, actions: [], onOpen: onOpen) { _ in }
    }

    /// Creates a conversation's row with actions.
    ///
    /// - Parameters:
    ///   - thread: What the row shows.
    ///   - actions: What a person may do to the conversation from its row. Each shows where it applies to the
    ///     conversation as it is.
    ///   - onOpen: What a tap does: open the conversation.
    ///   - perform: What each action does, with the action the person chose. Delete runs as soon as it's chosen, so
    ///     the app asks first or offers to undo it.
    public init(
        _ thread: ThreadSummary,
        actions: Set<ThreadAction>,
        onOpen: @escaping () -> Void,
        perform: @escaping (ThreadAction) -> Void
    ) {
        self.thread = thread
        self.actions = actions
        self.onOpen = onOpen
        self.perform = perform
        peek = EmptyView()
        hasPeek = false
    }
}

#Preview("Thread row") {
    let now = Date.now
    let threads = [
        ThreadSummary(
            id: "1",
            title: "Asha Rao",
            lastItem: .init(excerpt: Text(verbatim: "See you at 5"), date: now.addingTimeInterval(-300)),
            unreadCount: 3,
            mentionsYou: true,
            presence: .online
        ),
        ThreadSummary(
            id: "2",
            title: "Family",
            isGroup: true,
            lastItem: .init(
                kind: .photo,
                author: Text(verbatim: "You"),
                date: now.addingTimeInterval(-86_400),
                status: .read
            ),
            isMuted: true,
            isPinned: true
        ),
        ThreadSummary(id: "3", title: "Ravi Kumar", draft: Text(verbatim: "Call me back"), isMarkedUnread: true)
    ]
    return ThemesPreview {
        VStack(spacing: 0) {
            ForEach(threads) { thread in
                ThreadRow(thread, actions: Set(ThreadAction.allCases)) {} perform: { _ in }
            }
        }
        .frame(width: 360)
    }
}
