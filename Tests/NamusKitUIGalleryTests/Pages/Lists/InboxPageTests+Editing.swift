import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Editing the inbox: Edit offered only while there are rows to tick, a tap on a row ticking it and opening nothing,
/// opening refused, and Archive and Delete acting on what's ticked.
extension InboxPageTests {
    @Test("While editing, opening a chat is refused: it opens nothing and leaves the chat unread")
    func openingWhileEditing() throws {
        var inbox = ChatInbox(.editing, now: now)
        #expect(!inbox.canOpen)
        let openedWhileEditing = inbox.open("c101")
        #expect(!openedWhileEditing)
        #expect(try thread("c101", in: inbox).unreadCount == 3)
        inbox.endEditing()
        #expect(inbox.canOpen)
        let opened = inbox.open("c101")
        #expect(opened)
    }

    @Test("Drawn while editing, a row offers no actions, and a tap on it ticks it and opens nothing")
    func tappingWhileEditing() async throws {
        let model = HeldInbox(ChatInbox(.editing, now: now))
        let opened = HeldValue<[String]>([])
        let row = try thread("c103", in: model.inbox)
        let drawn = DrawnAccessibility(
            InboxRowHost(model: model, thread: row) { opened.value.append($0) }
                .frame(width: PhoneScreen.width)
        )
        #expect(drawn.applied.allSatisfy { $0.actions.isEmpty }, "no swipe or menu action while ticking")
        try drawn.activate { $0.activation?.value(as: ActionSource.self) != nil }
        await settle(drawn) { model.inbox.selection.contains("c103") }
        #expect(model.inbox.selection == ["c104", "c108", "c103"])
        #expect(opened.value.isEmpty)
    }

    @Test("Edit shows only while the inbox has rows to tick")
    func editOffered() {
        #expect(ChatInbox(.chats, now: now).canEdit)
        #expect(ChatInbox(.offline, now: now).canEdit)
        #expect(!ChatInbox(.empty, now: now).canEdit)
        #expect(!ChatInbox(.loading, now: now).canEdit)
        #expect(!ChatInbox(.failed, now: now).canEdit)
        var unread = ChatInbox(.unread, now: now)
        for id in ["c101", "g201", "g202", "c107"] {
            unread.perform(.markRead, on: id)
        }
        #expect(!unread.canEdit, "a filter with nothing in it has nothing to tick")
    }

    @Test("Editing ticks conversations; Archive and Delete act on those ticked, then editing ends")
    func editing() {
        var inbox = ChatInbox(.editing, now: now)
        #expect(inbox.isEditing)
        #expect(inbox.selection == ["c104", "c108"])
        inbox.archiveSelected()
        #expect(inbox.archivedCount == 4)
        #expect(!inbox.isEditing)
        #expect(inbox.selection.isEmpty)

        var other = ChatInbox(.chats, now: now)
        other.toggleSelection("c110")
        #expect(other.selection.isEmpty, "nothing ticks until editing starts")
        other.startEditing()
        other.toggleSelection("c110")
        other.deleteSelected()
        #expect(other.pendingDeletion == .selected(1))
        #expect(other.threads.contains { $0.id == "c110" }, "Delete asks first")
        other.confirmDeletion(.selected(1))
        #expect(!other.threads.contains { $0.id == "c110" })
        #expect(!other.isEditing)
        other.startEditing()
        other.toggleSelection("c103")
        other.endEditing()
        #expect(other.selection.isEmpty, "Done keeps nothing ticked")
    }
}

/// An inbox as an app's model holds it, for a row drawn on its own.
@MainActor
@Observable
private final class HeldInbox {
    var inbox: ChatInbox

    init(_ inbox: ChatInbox) {
        self.inbox = inbox
    }
}

/// One row of the inbox, drawn as its list draws it, over the inbox `model` holds.
private struct InboxRowHost: View {
    @Bindable var model: HeldInbox
    let thread: ThreadSummary
    let open: (String) -> Void

    var body: some View {
        InboxRow(thread: thread, inbox: $model.inbox, filter: .all, open: open)
    }
}
