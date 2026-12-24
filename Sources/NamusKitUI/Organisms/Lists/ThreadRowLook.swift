import NamusKitCore
import SwiftUI

/// What a conversation's row shows on its second line, which actions it offers where, what they do, and what VoiceOver
/// hears of its marks.
enum ThreadRowLook {
    /// Where a person chose an action: a swipe in a list, the action's name, which VoiceOver, Voice Control and Full
    /// Keyboard Access offer in its place, or the row's menu.
    enum Source: Sendable, CaseIterable {
        case swipe, action, menu
    }

    /// The actions a row shows, each in order: at its leading edge, at its trailing edge, and in its menu.
    struct Placement: Equatable {
        /// Behind the leading edge: reading and pinning, the first of them run by a full swipe.
        let leading: [ThreadAction]
        /// Behind the trailing edge: archiving, muting and deleting, the first of them run by a full swipe unless it's
        /// deleting.
        let trailing: [ThreadAction]
        /// In the menu, and among VoiceOver's actions: every one shown.
        let menu: [ThreadAction]

        /// Whether a full swipe from the trailing edge runs its first action: never where that's Delete, so a swipe
        /// that goes too far can't delete a conversation, which needs a tap on Delete itself.
        var allowsFullTrailingSwipe: Bool {
            trailing.first != .delete
        }
    }

    /// What the row's VoiceOver actions run: one of the app's actions, loading the subject's photo again, or one of
    /// the app's menu items.
    enum Choice: Hashable, Sendable {
        /// One of the app's actions on the conversation.
        case own(ThreadAction)
        /// Loading the subject's photo again, once it failed.
        case retry
        /// The app's menu item with this identifier.
        case menuItem(MenuAction.ID)
    }

    /// What the row's second line shows.
    enum Preview: Equatable {
        /// What the other person is composing, which shows in place of anything else.
        case composing(Presence.Composing)
        /// The words the person started writing and hasn't sent.
        case draft(Text)
        /// The last item in the conversation.
        case item(ThreadSummary.LastItem)
        /// Nothing: the conversation is empty.
        case nothing
    }

    /// The actions behind the leading edge, in order: the one that applies of each pair.
    static let leadingOrder: [ThreadAction] = [.markRead, .markUnread, .pin, .unpin]
    /// The actions behind the trailing edge, in order: the one that applies of each pair.
    static let trailingOrder: [ThreadAction] = [.archive, .mute, .unmute, .delete]

    /// Where each action of `offered` that applies to `thread` as it is shows: Pin or Unpin, never both, and so on.
    static func placement(_ offered: Set<ThreadAction>, for thread: ThreadSummary) -> Placement {
        func shown(_ order: [ThreadAction]) -> [ThreadAction] {
            order.filter { offered.contains($0) && $0.applies(to: thread) }
        }
        return Placement(
            leading: shown(leadingOrder),
            trailing: shown(trailingOrder),
            menu: shown(ThreadAction.allCases)
        )
    }

    /// What the second line shows for `thread`: the other person, or a member of a group, composing, else a draft,
    /// else the last item.
    static func preview(of thread: ThreadSummary) -> Preview {
        if case .composing(let kind) = thread.presence {
            return .composing(kind)
        }
        if let draft = thread.draft {
            return .draft(draft)
        }
        if let item = thread.lastItem {
            return .item(item)
        }
        return .nothing
    }

    /// Runs the app's menu item `id` among `menuItems`, written to `events` by its place first; nothing, and nothing
    /// written, for one the menu no longer holds.
    @MainActor
    static func run(menuItem id: MenuAction.ID, in menuItems: [MenuAction], events: ThreadRowEvents) {
        menuItems.run(id) { events.menuItemChosen(index: $0) }
    }

    /// What a tap on the row does: writes it, with the conversation's identifier redacted, then runs `onOpen`.
    static func open(_ id: String, events: ThreadRowEvents, onOpen: () -> Void) {
        events.opened(id: id)
        onOpen()
    }

    /// What choosing `action` from `source` does: writes it, then runs the app's `perform`.
    static func perform(
        _ action: ThreadAction,
        from source: Source,
        events: ThreadRowEvents,
        perform: (ThreadAction) -> Void
    ) {
        switch source {
        case .swipe, .action:
            events.swipeAction(action, source: source)
        case .menu:
            events.contextAction(action)
        }
        perform(action)
    }

    /// What VoiceOver and Voice Control get of the row's button, beyond its words: the menu's `actions` among its own,
    /// by name, as a swipe offers them in a list, then "Try Again" where the subject's `photo` failed to load, then the
    /// app's `menuItems` under their titles, in order; and the conversation's `title` as the name Voice Control answers
    /// to, where the button's words are long.
    static func accessibility(
        title: String,
        actions: [ThreadAction],
        photo: LoadedImageReading? = nil,
        menuItems: [MenuAction] = []
    ) -> ViewAccessibility {
        let own = actions.map { ViewAccessibility.NamedAction(.kit($0.title), runs: Choice.own($0)) }
        let items = menuItems.map { ViewAccessibility.NamedAction(.given($0.title), runs: Choice.menuItem($0.id)) }
        return ViewAccessibility(
            actions: own + (photo?.actions(retry: Choice.retry) ?? []) + items,
            inputLabels: [.given(Text(verbatim: title))]
        )
    }

    /// What VoiceOver hears of the picture: its "Online" after the row's words, which name the conversation, by a
    /// lower sort priority within the row's one button, as a list row's leading content is.
    static let leadingAccessibility = ViewAccessibility(sortPriority: -1)

    /// What VoiceOver hears of the name, the marks after it, and the subject: read after the unread count and before
    /// the time, by a sort priority between theirs, so a subject on the line under the name still comes with it.
    static let titleAccessibility = ViewAccessibility(sortPriority: 0.5)

    /// What VoiceOver hears of the subject's line: one part, its title then its price, read with the name.
    static let subjectAccessibility = ViewAccessibility(element: .combined, sortPriority: 0.5)

    /// How many lines the preview takes: one under a subject, so the row stays about as tall as without one, two
    /// otherwise, and as many as it needs at accessibility text sizes (`stacksContent`).
    static func previewLineLimit(hasSubject: Bool, stacksContent: Bool) -> Int? {
        if stacksContent {
            return nil
        }
        return hasSubject ? 1 : 2
    }

    /// What VoiceOver hears of the last item's line, as one part of the row: who wrote it where the app names them,
    /// then what it is as a quote of it reads, the kind's word with its words or length, and its delivery mark's
    /// name after them, the order people read a conversation in, such as "You: Photo, At the beach, Read".
    static func itemAccessibility(_ item: ThreadSummary.LastItem) -> ViewAccessibility {
        let content = SpokenList.joined(item.kind.spokenParts(excerpt: item.excerpt)) ?? Text(verbatim: "")
        let words = item.author.map { authored($0, content) } ?? content
        let status = item.status.map { Text($0.spokenName) }
        return .reading(.given(SpokenList.joined([words] + [status].compactMap(\.self)) ?? words))
    }

    /// What VoiceOver hears of the unread mark: "3 unread" for a count, "Unread" for the person's own mark, read
    /// first among the row's parts, so a person knows which conversations are new before their names; nil while
    /// nothing is unread.
    static func unreadAccessibility(_ thread: ThreadSummary) -> ViewAccessibility? {
        let words: LocalizedStringResource
        if thread.shownUnreadCount > 0 {
            words = unreadCount(thread.shownUnreadCount)
        } else if thread.isMarkedUnread {
            words = KitWords.unread
        } else {
            return nil
        }
        return ViewAccessibility(element: .ignoringParts, label: .words(.kit(words)), sortPriority: 1)
    }

    /// What VoiceOver hears of the crossed-out bell on a muted conversation: "Muted".
    static let mutedAccessibility = ViewAccessibility.reading(.kit(mutedWords))

    /// What VoiceOver hears of the pin on a pinned conversation: "Pinned".
    static let pinnedAccessibility = ViewAccessibility.reading(.kit(KitWords.pinned))

    /// What VoiceOver hears of the "@" on a conversation where an unread item mentions the person: "Mentions you".
    static let mentionAccessibility = ViewAccessibility.reading(.kit(mentionWords))

    /// "3 unread": how many items in a conversation the person hasn't read.
    static func unreadCount(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) unread",
            bundle: #bundle,
            comment: """
                VoiceOver's reading of the count on a conversation's row: how many of its items the person hasn't \
                read, such as 3 unread. The one form is for a single item.
                """
        )
    }

    /// "Muted": a conversation whose notifications the person silenced.
    static var mutedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Muted",
            bundle: #bundle,
            comment: """
                VoiceOver's name for the crossed-out bell on a conversation's row: its notifications are silenced.
                """
        )
    }

    /// "Mentions you": an unread item in the conversation names the person.
    static var mentionWords: LocalizedStringResource {
        LocalizedStringResource(
            "Mentions you",
            bundle: #bundle,
            comment: "VoiceOver's name for the @ on a conversation's row: an unread message in it mentions the person."
        )
    }

    /// "typing…": what the other person is composing, shown on the row's second line in place of the last item, and
    /// under their name in a ``PersonTitle``.
    static func composingWords(_ kind: Presence.Composing) -> LocalizedStringResource {
        switch kind {
        case .text:
            LocalizedStringResource(
                "typing…",
                bundle: #bundle,
                comment: """
                    A conversation's row, in place of its last message, or the line under the person's name at the \
                    top of a conversation, while the other person types.
                    """
            )
        case .audio:
            LocalizedStringResource(
                "recording audio…",
                bundle: #bundle,
                comment: """
                    A conversation's row, in place of its last message, or the line under the person's name at the \
                    top of a conversation, while the other person records a voice clip.
                    """
            )
        case .media:
            LocalizedStringResource(
                "sending a photo or file…",
                bundle: #bundle,
                comment: """
                    A conversation's row, in place of its last message, or the line under the person's name at the \
                    top of a conversation, while the other person chooses a photo, a video or a file to send.
                    """
            )
        }
    }

    /// "Draft: Call me": the words the person started writing, shown in place of the last item.
    static func draft(_ words: Text) -> Text {
        Text(
            "Draft: \(words)",
            bundle: #bundle,
            comment: """
                A conversation's row, in place of its last message: words the person started writing, not sent yet.
                """
        )
    }

    /// "You: See you at 5": who wrote the last item, then its words or the word for what it is. Keyed, so its
    /// punctuation can differ from a table cell's, whose English is the same.
    static func authored(_ author: Text, _ words: Text) -> Text {
        Text(
            "thread-row.authored \(author) \(words)",
            bundle: #bundle,
            comment: """
                A conversation's last message on its row: who wrote it, You or a member of a group, then its words or \
                the kind of thing it is, such as You: See you at 5, or Asha: Photo.
                """
        )
    }
}

/// What a conversation's row writes to the log, under "ui.thread-row": a person opening it, with its identifier
/// redacted, each action they choose, by its kind and where they chose it, and each of the app's menu items they
/// choose, by its place. Never its title, its words, who it's with or what it's about, or an item's words.
struct ThreadRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.thread-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the conversation `id`.
    func opened(id: String) {
        log.info("opened id=\(redacted: id)")
    }

    /// A person chose `action` by a swipe, or by its name in VoiceOver's actions, as `source` says.
    func swipeAction(_ action: ThreadAction, source: ThreadRowLook.Source) {
        log.info("swipeAction kind=\(name: action) source=\(name: source)")
    }

    /// A person chose `action` from the row's menu.
    func contextAction(_ action: ThreadAction) {
        log.info("contextAction kind=\(name: action)")
    }

    /// A person chose the app's menu item at `index`, from 0, from the menu or by its name.
    func menuItemChosen(index: Int) {
        log.info("menuItemChosen index=\(index)")
    }
}

/// A conversation row's sizes where it's drawn: its tokens over the theme's.
struct ThreadRowMetrics: Hashable {
    /// The space between the picture and the words, and between the parts of each line.
    let spacing: CGFloat
    /// The picture's size.
    let avatarSize: Avatar.Size

    /// The metrics of a row with `tokens` in `theme`.
    init(_ tokens: ThreadRowTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        avatarSize = tokens.avatarSize ?? .large
    }
}
