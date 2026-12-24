import Foundation
import NamusKitUI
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

/// The person's conversations, as the inbox keeps them: each one as its page last left it, read or not, pinned, muted
/// or archived, until it's deleted; the filter chosen; the conversations ticked while editing; and what Delete asks
/// about. A value the page keeps, its archive's list too; every action on a row, every open, every edit and every
/// deletion goes through it, an opened conversation's page changes it through ``subscript(conversation:)``, and the
/// rows are worked out from it.
struct ChatInbox: Equatable {
    /// Which conversations a list of the inbox shows: those in it, all of them, those unread or marked so, or the
    /// groups; or those archived, out of it.
    enum Filter: String, CaseIterable {
        case all
        case unread
        case groups
        case archived

        /// The filters the inbox's chips offer: those over the conversations in it.
        static let chips: [Filter] = [.all, .unread, .groups]

        /// The filter's chip, by its name in words.
        var option: FilterFacet.Option {
            FilterFacet.Option(id: rawValue, title: Text(verbatim: PageNames.words(rawValue)))
        }

        /// Whether the filter shows `chat`: the archive those archived, the others those in the inbox they pick.
        func includes(_ chat: ListedChat) -> Bool {
            switch self {
            case .archived: chat.isArchived
            case .all: !chat.isArchived
            case .unread: !chat.isArchived && (chat.unreadCount > 0 || chat.isMarkedUnread)
            case .groups: !chat.isArchived && chat.thread.subject.isGroup
            }
        }
    }

    /// What Delete is about to delete, while it asks: one conversation, or those ticked.
    enum Deletion: Equatable {
        case chat(String)
        case selected(Int)

        /// What Delete asks.
        var question: String {
            switch self {
            case .chat, .selected(1): "Delete this chat?"
            case .selected(let count): "Delete \(count) chats?"
            }
        }
    }

    /// Every conversation, those archived too, each as its page last left it.
    private(set) var chats: [ListedChat]
    /// Which conversations the inbox's own list shows, by its chips.
    var filter = Filter.all
    /// Whether the person is ticking conversations.
    private(set) var isEditing = false
    /// The conversations ticked.
    private(set) var selection: Set<String> = []
    /// What Delete asks about before it deletes; nil while it asks nothing.
    private(set) var pendingDeletion: Deletion?
    private var loadPhase = ContentPhase.loaded

    /// The inbox in `state`, at `now`.
    init(_ state: InboxState, now: Date) {
        chats = state == .empty ? [] : SampleChats.chats(at: now).map(ListedChat.init)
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

    /// The inbox's own rows, those its chips' ``filter`` shows.
    var threads: [ThreadSummary] {
        threads(in: filter)
    }

    /// The rows `filter` shows, pinned first, then the newest first.
    func threads(in filter: Filter) -> [ThreadSummary] {
        chats.filter(filter.includes)
            .sorted(by: Self.isListedBefore)
            .map { $0.summary() }
    }

    /// How many conversations are archived, for the row that opens them.
    var archivedCount: Int {
        chats.count(where: Filter.archived.includes)
    }

    /// What the inbox's own list shows: its rows, its empty state with none to show, or the load's phase.
    var phase: ContentPhase {
        phase(of: filter)
    }

    /// What the list of `filter` shows: its rows, its empty state with none to show, or the load's phase.
    func phase(of filter: Filter) -> ContentPhase {
        loadPhase.shown(isEmpty: threads(in: filter).isEmpty)
    }

    /// Whether Edit shows, to tick the inbox's own rows: while there are rows to tick.
    var canEdit: Bool {
        switch phase {
        case .loaded, .offline: true
        case .loading, .empty, .failed: false
        }
    }

    /// Whether a tap opens a conversation: not while the person ticks them, when a tap ticks it instead.
    var canOpen: Bool {
        !isEditing
    }

    /// What a person may do to each row of the list of `filter`: everything, bar archiving in the archive.
    func actions(in filter: Filter) -> Set<ThreadAction> {
        filter == .archived ? Set(ThreadAction.allCases).subtracting([.archive]) : Set(ThreadAction.allCases)
    }

    /// Does `action` to the conversation `id`: reading it reads everything in it; archiving unpins it; Delete asks
    /// first, and ``confirmDeletion(_:)`` deletes.
    mutating func perform(_ action: ThreadAction, on id: String) {
        switch action {
        case .markRead: update(id) { $0.markRead() }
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
        case .delete: pendingDeletion = .chat(id)
        }
    }

    /// Opens the conversation `id` where the person stopped reading, under the line that counts what they hadn't, with
    /// everything else as they left it, and reads it; false where it doesn't open. Refused while the person ticks
    /// conversations, so a tap meant to tick one never opens it or reads it.
    mutating func open(_ id: String) -> Bool {
        guard canOpen, let index = chats.firstIndex(where: { $0.id == id }) else { return false }
        chats[index].open()
        return true
    }

    /// The conversation `id` as its page changes it, through a binding, so its row and its next opening show what was
    /// done in it; nil where the inbox holds none by that identifier.
    subscript(conversation id: String) -> ChatThread? {
        get { chats.first { $0.id == id }?.thread }
        set {
            guard let newValue else { return }
            update(id) { $0.thread = newValue }
        }
    }

    /// Ticks the conversation `id`, or unticks it, while the person ticks conversations.
    mutating func toggleSelection(_ id: String) {
        guard isEditing else { return }
        if selection.remove(id) == nil {
            selection.insert(id)
        }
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

    /// Asks before deleting the conversations ticked.
    mutating func deleteSelected() {
        guard !selection.isEmpty else { return }
        pendingDeletion = .selected(selection.count)
    }

    /// What Delete asks about in the list of `filter`: one of its conversations, or, outside the archive, those
    /// ticked; nil while it asks nothing there. Each list asks only about its own, so a question shows once.
    func pendingDeletion(in filter: Filter) -> Deletion? {
        switch pendingDeletion {
        case .chat(let id): chats.contains { $0.id == id && filter.includes($0) } ? pendingDeletion : nil
        case .selected: filter == .archived ? nil : pendingDeletion
        case nil: nil
        }
    }

    /// Deletes what Delete asked about, `deletion`, as its answer does: one conversation, or those ticked, then stops
    /// ticking. It deletes whichever way the question closed first, so a dialog that clears its question before it
    /// runs its button still deletes.
    mutating func confirmDeletion(_ deletion: Deletion) {
        switch deletion {
        case .chat(let id):
            chats.removeAll { $0.id == id }
        case .selected:
            chats.removeAll { selection.contains($0.id) }
            endEditing()
        }
        pendingDeletion = nil
    }

    /// Keeps everything, as closing the question does.
    mutating func cancelDeletion() {
        pendingDeletion = nil
    }

    /// Loads the inbox again, after a failure.
    mutating func reload() {
        if loadPhase == .failed {
            loadPhase = .loaded
        }
    }

    private mutating func update(_ id: String, _ change: (inout ListedChat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        change(&chats[index])
    }

    /// Whether `chat` lists before `other`: pinned first, then by its newest item.
    private static func isListedBefore(_ chat: ListedChat, _ other: ListedChat) -> Bool {
        guard chat.isPinned == other.isPinned else { return chat.isPinned }
        return chat.isNewer(than: other)
    }
}
