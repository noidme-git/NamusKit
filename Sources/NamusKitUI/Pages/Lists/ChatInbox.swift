import Foundation
import SwiftUI

/// The states the inbox is shown in: every conversation; those unread; the groups; while the person ticks several;
/// the archived ones; none yet; offline with those it last had; a failed load; and loading.
enum InboxState: PageState {
    case chats
    case unread
    case groups
    case editing
    case archived
    case empty
    case offline
    case failed
    case loading

    static let gallery = InboxState.chats
}

/// Which conversations the inbox shows: all, those unread or marked so, or the groups.
enum InboxFilter: String, CaseIterable {
    case all
    case unread
    case groups

    /// The filter's chip, by its name in words.
    var option: FilterFacet.Option {
        FilterFacet.Option(id: rawValue, title: Text(verbatim: PageNames.words(rawValue)))
    }

    /// Whether the filter shows `chat`.
    func includes(_ chat: SampleChat) -> Bool {
        switch self {
        case .all: true
        case .unread: chat.unreadCount > 0 || chat.isMarkedUnread
        case .groups: chat.subject.isGroup
        }
    }
}

/// The person's conversations, as the inbox keeps them: each one read or not, pinned, muted or archived, until it's
/// deleted; the filter chosen; and the conversations ticked while editing. A value the page keeps; every action on a
/// row, every open and every edit goes through it, and the rows are worked out from it.
struct ChatInbox: Equatable {
    /// Every conversation, those archived too.
    private(set) var chats: [SampleChat]
    /// Which conversations show.
    var filter = InboxFilter.all
    /// Whether it lists the archived conversations, in place of the inbox.
    let isArchive: Bool
    /// Whether the person is ticking conversations.
    private(set) var isEditing = false
    /// The conversations ticked.
    var selection: Set<String> = []
    private var loadPhase = ContentPhase.loaded

    /// The inbox in `state`, at `now`.
    init(_ state: InboxState, now: Date) {
        chats = state == .empty ? [] : SampleChats.chats(at: now)
        isArchive = state == .archived
        switch state {
        case .unread:
            filter = .unread
        case .groups:
            filter = .groups
        case .editing:
            isEditing = true
            selection = ["c104", "c108"]
        case .offline:
            loadPhase = .offline(lastUpdated: now.addingTimeInterval(-5 * 60))
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        case .chats, .archived, .empty:
            break
        }
    }

    /// The rows, pinned first, then the newest first: those the filter shows, in the inbox or in the archive.
    var threads: [ThreadSummary] {
        chats.filter { $0.isArchived == isArchive && filter.includes($0) }
            .sorted(by: Self.isListedBefore)
            .map { Self.summary(of: $0) }
    }

    /// How many conversations are archived, for the row that opens them.
    var archivedCount: Int {
        chats.count(where: \.isArchived)
    }

    /// What the page shows: the rows, its empty state with none to show, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline: threads.isEmpty ? .empty : loadPhase
        case .loading, .empty, .failed: loadPhase
        }
    }

    /// What a person may do to each row: everything, bar archiving what's archived already.
    var actions: Set<ThreadAction> {
        isArchive ? Set(ThreadAction.allCases).subtracting([.archive]) : Set(ThreadAction.allCases)
    }

    /// Does `action` to the conversation `id`: reading it reads everything in it; archiving unpins it.
    mutating func perform(_ action: ThreadAction, on id: String) {
        switch action {
        case .markRead:
            update(id) { chat in
                chat.firstUnread = nil
                chat.isMarkedUnread = false
            }
        case .markUnread: update(id) { $0.isMarkedUnread = true }
        case .pin: update(id) { $0.isPinned = true }
        case .unpin: update(id) { $0.isPinned = false }
        case .mute: update(id) { $0.isMuted = true }
        case .unmute: update(id) { $0.isMuted = false }
        case .archive:
            update(id) { chat in
                chat.isArchived = true
                chat.isPinned = false
            }
        case .delete: chats.removeAll { $0.id == id }
        }
    }

    /// Opens the conversation `id`: hands it over as it was, at its first unread item with its draft, and reads it.
    mutating func open(_ id: String) -> SampleChat? {
        let chat = chats.first { $0.id == id }
        perform(.markRead, on: id)
        return chat
    }

    /// Starts ticking conversations, with none ticked.
    mutating func startEditing() {
        isEditing = true
        selection = []
    }

    /// Stops ticking, keeping nothing ticked.
    mutating func endEditing() {
        isEditing = false
        selection = []
    }

    /// Archives the conversations ticked, then stops ticking.
    mutating func archiveSelected() {
        for id in selection {
            perform(.archive, on: id)
        }
        endEditing()
    }

    /// Deletes the conversations ticked, then stops ticking.
    mutating func deleteSelected() {
        chats.removeAll { selection.contains($0.id) }
        endEditing()
    }

    /// Loads the inbox again, after a failure.
    mutating func reload() {
        if loadPhase == .failed {
            loadPhase = .loaded
        }
    }

    private mutating func update(_ id: String, _ change: (inout SampleChat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        change(&chats[index])
    }

    /// Whether `chat` lists before `other`: pinned first, then by its newest item.
    private static func isListedBefore(_ chat: SampleChat, _ other: SampleChat) -> Bool {
        guard chat.isPinned == other.isPinned else { return chat.isPinned }
        return (chat.messages.last?.date ?? .distantPast) > (other.messages.last?.date ?? .distantPast)
    }

    /// The row of `chat`: its name and picture, its last item, named in a group, its draft, its marks, and whether
    /// someone in it is typing. Given `item`, as a search shows a message it found, the row shows that item in place
    /// of the last, without the draft, the marks or the typing, which are the chat's and not the item's.
    static func summary(of chat: SampleChat, showing item: SampleMessage? = nil) -> ThreadSummary {
        var image: ImageReference?
        var presence = Presence.hidden
        var isGroup = false
        switch chat.subject {
        case .person(let contact):
            image = contact.photo
            presence = contact.presence
        case .group:
            isGroup = true
        }
        let isLive = item == nil
        if isLive, chat.typing != nil {
            presence = .composing(.text)
        }
        return ThreadSummary(
            id: chat.id,
            title: chat.subject.title,
            image: image,
            colorSeed: chat.id,
            isGroup: isGroup,
            lastItem: (item ?? chat.messages.last).map { message in
                ThreadSummary.LastItem(
                    kind: message.content.kind,
                    excerpt: message.content.excerpt.map { Text(verbatim: $0) },
                    author: isGroup ? message.author.map { Text(verbatim: SampleChats.contact($0).title) } : nil,
                    date: message.date,
                    status: message.status
                )
            },
            draft: isLive ? chat.draft.map { Text(verbatim: $0) } : nil,
            unreadCount: isLive ? chat.unreadCount : 0,
            isMarkedUnread: isLive && chat.isMarkedUnread,
            mentionsYou: isLive && chat.mentionsYou,
            isMuted: isLive && chat.isMuted,
            isPinned: isLive && chat.isPinned,
            presence: presence
        )
    }
}
