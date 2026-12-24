import NamusKitUI
import SwiftUI

/// The person's conversations, pinned first then the newest: each with its picture, its name, when its last item
/// came, the last item, a draft or who's typing, and its marks; filters for those unread and the groups over them,
/// and the Archived row that opens the archived ones. A tap opens the conversation where the person stopped reading,
/// as they left it, and what's done in it stays the inbox's, so its row shows it; a row's swipes and menu read, pin,
/// mute, archive and delete it; Edit, while there are rows, ticks several to archive or delete, and while it does, a
/// tap on a row ticks it and opens nothing. Delete asks first.
///
/// The archive is a list of the same inbox: what's archived in the inbox shows there at once, and its count is the
/// Archived row's. In the inbox's archived state, the page opens on it.
///
/// It fills the list template with ``ThreadRow``s, each a `selectableRow(isSelecting:isSelected:)` while editing, a
/// ``ListRow`` for Archived, a ``ChipGroup`` of filters, an ``ActionBar`` while editing, and ``EmptyState``s for none
/// and for a failure. A conversation opens as a ``ConversationScreen`` over the inbox's own.
struct InboxPage: View {
    @State private var inbox: ChatInbox
    private let opensArchive: Bool

    /// The inbox in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: InboxState, now: Date = .now) {
        _inbox = State(initialValue: ChatInbox(state, now: now))
        opensArchive = state == .archived
    }

    var body: some View {
        InboxList(inbox: $inbox, isArchive: opensArchive)
    }
}

/// One list of the inbox: its own rows, under its chips, or its archive's. Each list asks about deleting only its own
/// rows, so a question shows once though the inbox's list stays under the archive's.
private struct InboxList: View {
    @Binding var inbox: ChatInbox
    let isArchive: Bool

    /// The identifier of the conversation open over the list; nil while none is.
    @State private var opened: String?

    /// Which rows the list shows.
    private var filter: ChatInbox.Filter {
        isArchive ? .archived : inbox.filter
    }

    var body: some View {
        ListTemplate(phase: inbox.phase(of: filter)) {
            ForEach(inbox.threads(in: filter)) { thread in
                InboxRow(thread: thread, inbox: $inbox, filter: filter) { id in
                    opened = id
                }
            }
        } pinnedRows: {
            if !isArchive, inbox.archivedCount > 0 {
                NavigationLink {
                    InboxList(inbox: $inbox, isArchive: true)
                } label: {
                    ListRow(String("Archived")) {
                        Icon(systemImage: "archivebox")
                    } trailing: {
                        Text(verbatim: "\(inbox.archivedCount)")
                    }
                }
                .disabled(!inbox.canOpen)
            }
        } filters: {
            if !isArchive {
                ChipGroup(
                    String("Show"),
                    options: ChatInbox.Filter.chips.map(\.option),
                    selection: Binding { inbox.filter.rawValue } set: { chosen in
                        inbox.filter = chosen.flatMap { ChatInbox.Filter(rawValue: $0) } ?? .all
                    },
                    layout: .scrolling
                )
            }
        } bar: {
            if !isArchive, inbox.isEditing {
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
        .navigationTitle(Text(verbatim: isArchive ? "Archived" : "Chats"))
        .toolbar {
            if !isArchive, inbox.isEditing || inbox.canEdit {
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
        .navigationDestination(item: $opened) { id in
            if let thread = Binding($inbox[conversation: id]) {
                ConversationScreen(thread: thread)
            }
        }
        .confirmationDialog(
            Text(verbatim: inbox.pendingDeletion(in: filter)?.question ?? ""),
            isPresented: asksToDelete,
            titleVisibility: .visible,
            presenting: inbox.pendingDeletion(in: filter)
        ) { deletion in
            Button(String("Delete"), role: .destructive) { inbox.confirmDeletion(deletion) }
            Button(String("Cancel"), role: .cancel) { inbox.cancelDeletion() }
        }
    }

    /// Whether Delete is asking about one of this list's rows, as the inbox keeps it: the question closing any way
    /// keeps everything.
    private var asksToDelete: Binding<Bool> {
        Binding { inbox.pendingDeletion(in: filter) != nil } set: { isAsking in
            if !isAsking, inbox.pendingDeletion(in: filter) != nil {
                inbox.cancelDeletion()
            }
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
                inbox.deleteSelected()
            }
        ) {
            Text(verbatim: count == 1 ? "1 selected" : "\(count) selected")
        }
    }

    /// What the list shows with nothing to show: none yet, none archived, or none the filter shows, with the way
    /// back to all of them.
    @ViewBuilder
    private var emptyContent: some View {
        switch filter {
        case .archived:
            EmptyState(
                Text(verbatim: "No archived chats"),
                systemImage: "archivebox",
                description: Text(verbatim: "Chats you archive stay here, out of your list.")
            )
        case .all:
            EmptyState(
                Text(verbatim: "No chats yet"),
                systemImage: "message",
                description: Text(verbatim: "Start a chat with someone in your contacts.")
            )
        case .unread, .groups:
            EmptyState(
                Text(verbatim: filter == .unread ? "No unread chats" : "No groups"),
                systemImage: "line.3.horizontal.decrease.circle",
                description: Text(verbatim: "Nothing here matches this filter.")
            ) {
                Button(String("Show All Chats")) { inbox.filter = .all }
            }
        }
    }
}

/// One conversation's row as a list of the inbox shows it: a tap opens it, handing its identifier to `open`, and its
/// swipes and menu offer what the list allows; while the person ticks conversations, it offers nothing, and a tap ticks
/// it.
struct InboxRow: View {
    private let thread: ThreadSummary
    @Binding private var inbox: ChatInbox
    private let filter: ChatInbox.Filter
    private let open: (String) -> Void

    /// The row of `thread` in the list of `filter`, which changes `inbox` and hands the identifier of a conversation it
    /// opens to `open`.
    init(
        thread: ThreadSummary,
        inbox: Binding<ChatInbox>,
        filter: ChatInbox.Filter,
        open: @escaping (String) -> Void
    ) {
        self.thread = thread
        _inbox = inbox
        self.filter = filter
        self.open = open
    }

    var body: some View {
        let id = thread.id
        ThreadRow(thread, actions: inbox.isEditing ? [] : inbox.actions(in: filter)) {
            if inbox.open(id) {
                open(id)
            }
        } perform: { action in
            inbox.perform(action, on: id)
        }
        .selectableRow(
            isSelecting: inbox.isEditing,
            isSelected: Binding { inbox.selection.contains(id) } set: { _ in inbox.toggleSelection(id) }
        )
    }
}

#Preview("Inbox") {
    PagePreview(.inbox) { (state: InboxState) in
        InboxPage(state: state)
    }
}
