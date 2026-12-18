import SwiftUI

/// The person's conversations, pinned first then the newest: each with its picture, its name, when its last item
/// came, the last item, a draft or who's typing, and its marks; filters for those unread and the groups over them,
/// and the Archived row that opens the archived ones. A tap opens the conversation where the person stopped reading;
/// a row's swipes and menu read, pin, mute, archive and delete it; Edit ticks several to archive or delete. Delete
/// asks first.
///
/// It fills the list template with ``ThreadRow``s, a ``ListRow`` for Archived, a ``ChipGroup`` of filters, an
/// ``ActionBar`` while editing, and ``EmptyState``s for none and for a failure.
struct InboxPage: View {
    @State private var inbox: ChatInbox
    @State private var opened: OpenedChat?
    @State private var deletion: InboxDeletion?

    /// The inbox in `state`, at `now`.
    init(state: InboxState, now: Date = .now) {
        _inbox = State(initialValue: ChatInbox(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: inbox.phase, selection: $inbox.selection, isEditing: inbox.isEditing) {
            ForEach(inbox.threads) { thread in
                ThreadRow(thread, actions: inbox.isEditing ? [] : inbox.actions) {
                    if let chat = inbox.open(thread.id) {
                        opened = OpenedChat(chat: chat)
                    }
                } perform: { action in
                    if action == .delete {
                        deletion = .chat(thread.id)
                    } else {
                        inbox.perform(action, on: thread.id)
                    }
                }
            }
        } pinnedRows: {
            if !inbox.isArchive, inbox.archivedCount > 0 {
                NavigationLink {
                    InboxPage(state: .archived)
                } label: {
                    ListRow(String("Archived")) {
                        Icon(systemImage: "archivebox")
                    } trailing: {
                        Text(verbatim: "\(inbox.archivedCount)")
                    }
                }
            }
        } filters: {
            if !inbox.isArchive {
                ChipGroup(
                    String("Show"),
                    options: InboxFilter.allCases.map(\.option),
                    selection: Binding { inbox.filter.rawValue } set: { chosen in
                        inbox.filter = chosen.flatMap { InboxFilter(rawValue: $0) } ?? .all
                    },
                    layout: .scrolling
                )
            }
        } bar: {
            if inbox.isEditing {
                editingBar
            }
        } empty: {
            emptyContent
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your chats"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                inbox.reload()
            }
        }
        .navigationTitle(Text(verbatim: inbox.isArchive ? "Archived" : "Chats"))
        .toolbar {
            if !inbox.isArchive, inbox.phase != .loading {
                ToolbarItem(placement: .primaryAction) {
                    Button(String(inbox.isEditing ? "Done" : "Edit")) {
                        if inbox.isEditing {
                            inbox.endEditing()
                        } else {
                            inbox.startEditing()
                        }
                    }
                }
            }
        }
        .navigationDestination(item: $opened) { opened in
            ConversationPage(chat: opened.chat)
        }
        .confirmationDialog(
            Text(verbatim: deletion?.question ?? ""),
            isPresented: Binding { deletion != nil } set: { if !$0 { deletion = nil } },
            titleVisibility: .visible,
            presenting: deletion
        ) { deletion in
            Button(String("Delete"), role: .destructive) { delete(deletion) }
            Button(String("Cancel"), role: .cancel) {}
        }
    }

    /// Archive and Delete for the conversations ticked, under how many are.
    private var editingBar: some View {
        let count = inbox.selection.count
        return ActionBar(
            primary: BarAction(Text(verbatim: "Archive"), systemImage: "archivebox", isEnabled: count > 0) {
                inbox.archiveSelected()
            },
            secondary: BarAction(
                Text(verbatim: "Delete"), systemImage: "trash", role: .destructive, isEnabled: count > 0
            ) {
                deletion = .selected(count)
            }
        ) {
            Text(verbatim: count == 1 ? "1 selected" : "\(count) selected")
        }
    }

    /// What the inbox shows with nothing to show: none yet, none archived, or none the filter shows, with the way
    /// back to all of them.
    @ViewBuilder
    private var emptyContent: some View {
        if inbox.isArchive {
            EmptyState(
                Text(verbatim: "No archived chats"),
                systemImage: "archivebox",
                description: Text(verbatim: "Chats you archive stay here, out of your list.")
            )
        } else if inbox.filter == .all {
            EmptyState(
                Text(verbatim: "No chats yet"),
                systemImage: "message",
                description: Text(verbatim: "Start a chat with someone in your contacts.")
            )
        } else {
            EmptyState(
                Text(verbatim: inbox.filter == .unread ? "No unread chats" : "No groups"),
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text(verbatim: "Nothing here matches this filter.")
            ) {
                Button(String("Show All Chats")) { inbox.filter = .all }
            }
        }
    }

    /// Deletes what Delete asked about.
    private func delete(_ deletion: InboxDeletion) {
        switch deletion {
        case .chat(let id): inbox.perform(.delete, on: id)
        case .selected: inbox.deleteSelected()
        }
    }
}

/// A conversation a page opened, from the inbox or a search, as it was when the person opened it; it opens once for
/// its identity.
struct OpenedChat: Identifiable, Hashable {
    let chat: SampleChat

    var id: String {
        chat.id
    }

    static func == (lhs: OpenedChat, rhs: OpenedChat) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

/// What Delete is about to delete, while it asks: one conversation, or those ticked.
private enum InboxDeletion: Equatable {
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

#Preview("Inbox") {
    PagePreview(.inbox) { (state: InboxState) in
        InboxPage(state: state)
    }
}
