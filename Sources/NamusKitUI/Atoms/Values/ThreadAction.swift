import Foundation

/// What a person can do to a conversation from its row in a list: by a swipe, its menu, or VoiceOver's actions.
///
/// The app passes a ``ThreadRow`` the actions it offers, and the row shows each where it applies to the conversation
/// as it is: Pin while it isn't pinned and Unpin while it is, Mark as Read while it's unread and Mark as Unread while
/// it isn't, Mute and Unmute the same way; Archive and Delete always. So the action the app is told is the one the
/// person chose, never a toggle of a state that may have changed.
///
/// ```swift
/// ThreadRow(thread, actions: Set(ThreadAction.allCases)) {
///     open(thread)
/// } perform: { action in
///     inbox.apply(action, to: thread.id)
/// }
/// ```
public enum ThreadAction: Sendable, Hashable, CaseIterable {
    /// Marks every item in it read.
    case markRead
    /// Marks it unread, so it shows as unread with nothing new in it.
    case markUnread
    /// Keeps it at the top of the list.
    case pin
    /// Lets it take its place among the others again.
    case unpin
    /// Silences its notifications.
    case mute
    /// Lets its notifications sound again.
    case unmute
    /// Moves it out of the list, into the app's archive.
    case archive
    /// Deletes it. The row runs it as soon as it's chosen, though never from a full swipe, so the app asks first, or
    /// offers to undo it, in its `perform`.
    case delete

    /// Whether the action applies to `thread` as it is: marking read while it's unread, by its count or by the
    /// person's mark, and unread while it isn't; pinning while it isn't pinned, and unpinning while it is; muting while
    /// it isn't muted, and unmuting while it is; archiving and deleting always.
    func applies(to thread: ThreadSummary) -> Bool {
        switch self {
        case .markRead: thread.isUnread
        case .markUnread: !thread.isUnread
        case .pin: !thread.isPinned
        case .unpin: thread.isPinned
        case .mute: !thread.isMuted
        case .unmute: thread.isMuted
        case .archive, .delete: true
        }
    }

    /// The symbol a swipe's button and the menu show beside the action's name.
    var systemImage: String {
        switch self {
        case .markRead: "envelope.open"
        case .markUnread: "envelope.badge"
        case .pin: "pin"
        case .unpin: "pin.slash"
        case .mute: "bell.slash"
        case .unmute: "bell"
        case .archive: "archivebox"
        case .delete: "trash"
        }
    }

    /// What the action is called: on a swipe's button, in the menu and among VoiceOver's actions. A word only a
    /// conversation's row says is keyed, since "Pin" and "Archive" are nouns too; "Mute", "Unmute" and "Delete" are
    /// the words the kit's other views say as well.
    var title: LocalizedStringResource {
        switch self {
        case .markRead:
            LocalizedStringResource(
                "thread-action.mark-read",
                defaultValue: "Mark as Read",
                bundle: #bundle,
                comment: """
                    The swipe button, menu item and action on a conversation's row that marks everything in it read.
                    """
            )
        case .markUnread:
            LocalizedStringResource(
                "thread-action.mark-unread",
                defaultValue: "Mark as Unread",
                bundle: #bundle,
                comment: "The swipe button, menu item and action on a conversation's row that marks it unread again."
            )
        case .pin:
            LocalizedStringResource(
                "thread-action.pin",
                defaultValue: "Pin",
                bundle: #bundle,
                comment: "The swipe button, menu item and action on a conversation's row that keeps it at the top."
            )
        case .unpin:
            LocalizedStringResource(
                "thread-action.unpin",
                defaultValue: "Unpin",
                bundle: #bundle,
                comment: "The swipe button, menu item and action on a pinned conversation's row that unpins it."
            )
        case .mute:
            KitWords.mute
        case .unmute:
            KitWords.unmute
        case .archive:
            LocalizedStringResource(
                "thread-action.archive",
                defaultValue: "Archive",
                bundle: #bundle,
                comment: "The swipe button, menu item and action on a conversation's row that moves it to the archive."
            )
        case .delete:
            KitWords.delete
        }
    }
}
