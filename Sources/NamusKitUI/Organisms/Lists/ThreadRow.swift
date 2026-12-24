import NamusKitCore
import SwiftUI

/// One conversation in a list of them, such as a chat, a match, a seller's thread or a request: the other person's or
/// the group's picture, its name and when the last item came, what it's about where it's about something, and under
/// them the last item, a draft, or what the other person is composing, with the conversation's marks.
///
/// The row draws the app's ``ThreadSummary``. The picture loads through the app's image loader, as an avatar's
/// `photo(_:)` does, with initials until it arrives, and a dot while the other person is online. After the name come
/// the marks the app gives: what was checked about the other person, each kind once, and one status, such as "Top
/// rated", whose words, then its symbol, give way on a narrow line before the name is cut short. A conversation about
/// a subject, such as a listing, a booking or an order, shows the subject's photo in the picture's square, with the
/// avatar smaller on its corner, cut out of it, and the subject's title and price on a line under the name, where the
/// title is cut short before the price; the preview under it then takes one line. The last item shows
/// its delivery mark where the person sent it, who wrote it where the app names them, and its words, or the symbol
/// and word for what it is, such as "Photo"; a draft shows as "Draft: …", and "typing…" or "recording audio…" shows
/// in place of either while the other person composes. A muted conversation shows a crossed-out bell and its count in
/// quieter colours, a pinned one a pin, a mention an "@"; the time and the count show in the accent while anything is
/// unread, and a dot while the person marked it unread with nothing new.
///
/// A tap opens the conversation. The actions the app offers, ``ThreadAction``s, show where they apply to it as it is:
/// in a list, reading and pinning behind the leading edge and archiving, muting and deleting behind the trailing one,
/// a full swipe running the first of each, though never Delete; every one in its menu, which shows the app's `peek`
/// of the conversation where it gives one; and among VoiceOver's actions. The app's own `menuItems`, such as
/// "Report", follow the row's actions in its menu and among VoiceOver's actions, never on a swipe. The row runs
/// Delete as soon as it's chosen, so the app asks first or offers to undo it, in its `perform`.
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
///   author named; a last item the person sent, with its delivery mark; checks and a status after the name; about a
///   subject, with or without its photo and price; empty.
/// - Interactions: a tap opens it; a swipe in a list, the menu, or VoiceOver's actions run the app's actions; the
///   app's items in its menu and among VoiceOver's actions.
///
/// VoiceOver reads the row as one button: how many are unread first, then the name and the marks after it, such as
/// "Asha Rao, Phone verified, Top rated", whichever of them show, and the subject's title and price, the time in words,
/// the last item, with what kind it is and its delivery mark after its words, such as "You: Photo, At the beach, Read",
/// its marks by name, "Muted", "Pinned", "Mentions you", and "Online" last, with its actions by name, and "Try Again"
/// where the subject's photo failed to load; Voice Control answers to the conversation's name. The row shows the
/// theme's focus ring under a keyboard, takes taps across its whole width, at least the theme's row height tall, and
/// every part starts at the leading edge, so it mirrors in right-to-left languages; at accessibility text sizes the
/// marks after the name move under it, the time under them, and the conversation's marks under the last item. Its
/// spacing and its picture's size come from ``ThreadRowTokens``.
///
/// It writes to the log under "ui.thread-row", at info: a person opening it, with its identifier redacted, an action
/// chosen by a swipe or by name, with its kind and which, one chosen from the menu, with its kind, and each of the
/// app's menu items chosen, as `menuItemChosen` with its place in the menu, never its words. Never its
/// name, its words, who it's with or what it's about. Its picture and its subject's photo write their own loads and
/// retries, under "ui.loaded-image".
///
/// While its list selects rows, give it `selectableRow(isSelecting:isSelected:)` and no actions and no menu items, so
/// a tap ticks it.
/// Don't use it for an entry in a list of what happened: that's a ``NotificationRow``; or for a call: that's a
/// ``CallRow``.
///
/// - Made of: an ``Avatar`` with its `photo(_:)` and `presence(_:)`; the name in a text role, ``VerificationBadge``s
///   and a highlight after the name, and a ``TimestampText``; a ``DeliveryMark``, an ``Icon`` for the kind of content
///   and a ``DurationText``; ``Icon``s for its marks, a ``Badge`` for the count and the mention, and an
///   ``IndicatorDot``, with a ``TextMarkRoom``, as one button in the kit's mark style; for a subject, a
///   ``LoadedImage`` for its photo, with the avatar in a cut-out, its title in a text role and a ``PriceText``.
/// - Used by: an app's lists of conversations, matches, sellers' threads and requests.
public struct ThreadRow<Peek: View>: View {
    private let thread: ThreadSummary
    private let actions: Set<ThreadAction>
    private let menuItems: [MenuAction]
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
    ///   - menuItems: The app's own items, such as "Report", shown in the menu after the row's actions, in order, and
    ///     offered among VoiceOver's actions; none by default. Their identifiers are unique among them.
    ///   - onOpen: What a tap does: open the conversation.
    ///   - perform: What each action does, with the action the person chose. Delete runs as soon as it's chosen, so
    ///     the app asks first or offers to undo it.
    ///   - peek: What the menu shows above its actions, such as the conversation's latest items.
    public init(
        _ thread: ThreadSummary,
        actions: Set<ThreadAction>,
        menuItems: [MenuAction] = [],
        onOpen: @escaping () -> Void,
        perform: @escaping (ThreadAction) -> Void,
        @ViewBuilder peek: () -> Peek
    ) {
        self.thread = thread
        self.actions = actions
        self.menuItems = menuItems
        self.onOpen = onOpen
        self.perform = perform
        self.peek = peek()
        hasPeek = true
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the subject photo's load is, as the photo reports it.
    @State private var subjectPhotoStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the subject's photo again.
    @State private var retries = 0

    /// The row. Its menu is always attached, empty while no action applies, which shows no menu, so the row keeps its
    /// identity, and its picture its photo, as its actions come and go with its state.
    public var body: some View {
        let metrics = ThreadRowMetrics(theme.components.threadRow, in: theme)
        let events = ThreadRowEvents(log: log)
        let placement = ThreadRowLook.placement(actions, for: thread)
        let photo = thread.subject?.image.map {
            LoadedImageReading(subjectPhotoStage, of: $0, hasLoader: loader != nil)
        }
        let accessibility = ThreadRowLook.accessibility(
            title: thread.title,
            actions: placement.menu,
            photo: photo,
            menuItems: menuItems
        )
        let row = Button {
            ThreadRowLook.open(thread.id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(accessibility) { (choice: ThreadRowLook.Choice) in
            run(choice, events: events)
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

    /// Runs what VoiceOver chose: one of the app's actions, or loading the subject's photo again.
    private func run(_ choice: ThreadRowLook.Choice, events: ThreadRowEvents) {
        switch choice {
        case .own(let action):
            ThreadRowLook.perform(action, from: .action, events: events, perform: perform)
        case .retry:
            LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
        case .menuItem(let id):
            ThreadRowLook.run(menuItem: id, in: menuItems, events: events)
        }
    }

    /// The menu's buttons, one for each action shown, in order, then the app's items, in its order.
    @ViewBuilder
    private func menu(_ actions: [ThreadAction], events: ThreadRowEvents) -> some View {
        ForEach(actions, id: \.self) { action in
            button(action, from: .menu, events: events)
        }
        ForEach(menuItems) { item in
            MenuActionButton(item: item) {
                ThreadRowLook.run(menuItem: item.id, in: menuItems, events: events)
            }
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

    /// The picture, then the name and the time over the subject, and the last item and the marks.
    private func content(metrics: ThreadRowMetrics) -> some View {
        HStack(spacing: metrics.spacing) {
            ThreadRowPicture(thread: thread, size: metrics.avatarSize, photoStage: $subjectPhotoStage, retries: retries)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                line(spacing: metrics.spacing) {
                    name
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let date = thread.lastItem?.date {
                        time(date)
                    }
                }
                if let subject = thread.subject {
                    subjectLine(subject, spacing: metrics.spacing)
                }
                line(spacing: metrics.spacing) {
                    ThreadRowPreview(thread: thread)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    ThreadRowMarks(thread: thread)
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
                .viewAccessibility(ThreadRowLook.titleAccessibility)
            NameMarks(thread.verifications, highlight: thread.highlight)
                .viewAccessibility(ThreadRowLook.titleAccessibility)
        }
    }

    /// What the conversation is about: its title, cut short before its price, which is offered the line first and
    /// stays whole, wrapping only where it's wider than the line; the price under it at accessibility text sizes, where
    /// both wrap.
    private func subjectLine(_ subject: ThreadSummary.Subject, spacing: CGFloat) -> some View {
        line(spacing: spacing) {
            subject.title
                .textRole(.tag)
                .lineLimit(theme.labelLineLimit)
            if let price = subject.price {
                PriceText(price)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(ThreadRowLook.subjectAccessibility)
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
}

extension ThreadRow where Peek == EmptyView {
    /// Creates a conversation's row that only opens it, with no actions and no menu items, such as in a list that
    /// selects rows.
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
    ///   - menuItems: The app's own items, such as "Report", shown in the menu after the row's actions, in order, and
    ///     offered among VoiceOver's actions; none by default. Their identifiers are unique among them.
    ///   - onOpen: What a tap does: open the conversation.
    ///   - perform: What each action does, with the action the person chose. Delete runs as soon as it's chosen, so
    ///     the app asks first or offers to undo it.
    public init(
        _ thread: ThreadSummary,
        actions: Set<ThreadAction>,
        menuItems: [MenuAction] = [],
        onOpen: @escaping () -> Void,
        perform: @escaping (ThreadAction) -> Void
    ) {
        self.thread = thread
        self.actions = actions
        self.menuItems = menuItems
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
        ThreadSummary(id: "3", title: "Ravi Kumar", draft: Text(verbatim: "Call me back"), isMarkedUnread: true),
        ThreadSummary(
            id: "4",
            title: "Meera Iyer",
            verifications: [.phone],
            highlight: Highlight(Text(verbatim: "Top rated"), systemImage: "star.fill"),
            subject: .init(
                Text(verbatim: "Road bike, 21 gears"),
                image: ImageReference(id: "bike"),
                price: Pricing(amount: 12_500, currencyCode: "INR")
            ),
            lastItem: .init(excerpt: Text(verbatim: "Is it still available?"), date: now.addingTimeInterval(-60)),
            unreadCount: 1,
            presence: .online
        )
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
