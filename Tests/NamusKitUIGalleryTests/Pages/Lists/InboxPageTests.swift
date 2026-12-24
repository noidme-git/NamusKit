import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The inbox of conversations: pinned first then the newest, each row's marks, the filters, reading, pinning, muting,
/// archiving and deleting, which asks first, opening a conversation, the archive of the same inbox, each state's phase,
/// what it writes, and its drawing in both directions and at the largest text size. Editing is in
/// `InboxPageTests+Editing.swift`.
@MainActor
struct InboxPageTests {
    let now = SampleChats.moment

    func thread(_ id: String, in inbox: ChatInbox) throws -> ThreadSummary {
        try #require(inbox.threads.first { $0.id == id })
    }

    @Test("Pinned conversations come first, then the newest; archived ones stay out, counted on their own row")
    func order() {
        let inbox = ChatInbox(.chats, now: now)
        #expect(inbox.threads.map(\.id) == [
            "c101", "g201", "c110", "c103", "g203", "c104", "g202", "c106", "c107", "c108"
        ])
        #expect(inbox.archivedCount == 2)
        #expect(inbox.threads(in: .archived).map(\.id) == ["c105", "g204"])
    }

    @Test("Each row says what's going on: unread, a mention, typing, a draft, muted, pinned, marked unread, the ticks")
    func marks() throws {
        let inbox = ChatInbox(.chats, now: now)
        let priya = try thread("c101", in: inbox)
        #expect(priya.unreadCount == 3)
        #expect(priya.isPinned)
        #expect(priya.presence == .online)
        #expect(priya.lastItem?.kind == .photo)
        let trek = try thread("g201", in: inbox)
        #expect(trek.isGroup)
        #expect(trek.unreadCount == 3)
        #expect(trek.mentionsYou, "Farhan's answer quotes the person")
        #expect(trek.presence == .composing(.text))
        #expect(trek.lastItem?.author == Text(verbatim: "Devika"))
        #expect(try thread("c103", in: inbox).presence == .composing(.text))
        #expect(try thread("c104", in: inbox).draft == Text(verbatim: "Can you send the trail map"))
        let family = try thread("g202", in: inbox)
        #expect(family.isMuted)
        #expect(family.unreadCount == 4)
        #expect(try thread("c107", in: inbox).isMarkedUnread)
        #expect(try thread("c108", in: inbox).lastItem?.status == .delivered)
        let anita = try thread("c106", in: inbox)
        #expect(anita.lastItem?.kind == .voice(.seconds(42)))
        #expect(anita.lastItem?.status == .read)
        #expect(anita.lastItem?.author == nil, "the person's own items name no one")
    }

    @Test("Unread shows what's unread or marked so; Groups shows the groups; All shows everything again")
    func filters() {
        #expect(ChatInbox(.unread, now: now).threads.map(\.id) == ["c101", "g201", "g202", "c107"])
        var inbox = ChatInbox(.groups, now: now)
        #expect(inbox.threads.map(\.id) == ["g201", "g203", "g202"])
        inbox.filter = .all
        #expect(inbox.threads.count == 10)
    }

    @Test("Reading, marking unread, pinning and muting change the row; archiving moves it; deleting takes it away")
    func actions() throws {
        var inbox = ChatInbox(.chats, now: now)
        inbox.perform(.markRead, on: "c101")
        #expect(try thread("c101", in: inbox).unreadCount == 0)
        inbox.perform(.markUnread, on: "c103")
        #expect(try thread("c103", in: inbox).isMarkedUnread)
        inbox.perform(.markRead, on: "c103")
        #expect(try !thread("c103", in: inbox).isMarkedUnread)
        inbox.perform(.unpin, on: "c101")
        inbox.perform(.pin, on: "c108")
        #expect(Array(inbox.threads.map(\.id).prefix(4)) == ["c108", "g201", "c110", "c101"])
        inbox.perform(.mute, on: "c103")
        #expect(try thread("c103", in: inbox).isMuted)
        inbox.perform(.archive, on: "c104")
        #expect(!inbox.threads.contains { $0.id == "c104" })
        #expect(inbox.archivedCount == 3)
        inbox.perform(.delete, on: "c106")
        #expect(inbox.pendingDeletion == .chat("c106"))
        #expect(inbox.pendingDeletion?.question == "Delete this chat?")
        #expect(inbox.threads.contains { $0.id == "c106" }, "Delete asks first")
        inbox.confirmDeletion(.chat("c106"))
        #expect(!inbox.threads.contains { $0.id == "c106" })
        #expect(inbox.pendingDeletion == nil)
        #expect(inbox.archivedCount == 3)
    }

    @Test("Closing Delete's question keeps the chat; the answer deletes it, whichever way the question closed first")
    func deletingAsksFirst() {
        var inbox = ChatInbox(.chats, now: now)
        inbox.perform(.delete, on: "c103")
        inbox.cancelDeletion()
        #expect(inbox.pendingDeletion == nil)
        #expect(inbox.threads.contains { $0.id == "c103" })
        inbox.perform(.delete, on: "c103")
        inbox.cancelDeletion()
        inbox.confirmDeletion(.chat("c103"))
        #expect(!inbox.threads.contains { $0.id == "c103" }, "the dialog cleared its question, then ran Delete")
    }

    @Test("Archiving a chat puts it in the archive of the same inbox at once, counted as the Archived row counts it")
    func archive() {
        var inbox = ChatInbox(.chats, now: now)
        inbox.perform(.archive, on: "c108")
        #expect(inbox.threads(in: .archived).map(\.id).contains("c108"))
        #expect(inbox.threads(in: .archived).count == inbox.archivedCount)
        #expect(inbox.archivedCount == 3)
        #expect(!inbox.threads.contains { $0.id == "c108" })
        #expect(inbox.phase(of: .archived) == .loaded)
    }

    @Test("The archive offers no Archive; the inbox's own rows offer everything")
    func archiveActions() {
        let inbox = ChatInbox(.chats, now: now)
        #expect(!inbox.actions(in: .archived).contains(.archive))
        #expect(inbox.actions(in: .archived).contains(.delete))
        #expect(inbox.actions(in: .all) == Set(ThreadAction.allCases))
        #expect(inbox.actions(in: .unread) == Set(ThreadAction.allCases))
    }

    @Test("Each list asks only about its own: a chat in the archive's, those ticked in the inbox's")
    func deletionsByList() {
        var inbox = ChatInbox(.chats, now: now)
        inbox.perform(.delete, on: "c105")
        #expect(inbox.pendingDeletion(in: .archived) == .chat("c105"))
        #expect(inbox.pendingDeletion(in: .all) == nil, "the inbox's list under the archive's asks nothing")
        inbox.cancelDeletion()
        inbox.startEditing()
        inbox.toggleSelection("c103")
        inbox.deleteSelected()
        #expect(inbox.pendingDeletion(in: .all) == .selected(1))
        #expect(inbox.pendingDeletion(in: .archived) == nil)
    }

    @Test("A filter with nothing left in it shows the empty state")
    func emptyFilter() {
        var inbox = ChatInbox(.unread, now: now)
        for id in ["c101", "g201", "g202", "c107"] {
            inbox.perform(.markRead, on: id)
        }
        #expect(inbox.threads.isEmpty)
        #expect(inbox.phase == .empty)
        inbox.filter = .all
        #expect(inbox.phase == .loaded)
    }

    @Test("Opening a conversation opens it at its first unread item with its draft, and reads it")
    func opening() throws {
        var inbox = ChatInbox(.chats, now: now)
        let openedPriya = inbox.open("c101")
        #expect(openedPriya)
        #expect(inbox[conversation: "c101"]?.opening == ChatThread.unreadRow)
        #expect(try thread("c101", in: inbox).unreadCount == 0)
        let openedJoseph = inbox.open("c104")
        #expect(openedJoseph)
        #expect(inbox[conversation: "c104"]?.draft == "Can you send the trail map")
        let openedNobody = inbox.open("nobody")
        #expect(!openedNobody)
        #expect(inbox[conversation: "nobody"] == nil)
    }

    /// The inbox handed its conversation over as a copy, and nothing came back: what was sent and the draft left in
    /// the field were gone once it opened again, and its row showed neither.
    @Test("What's done in a conversation opened from the inbox stays: its row shows it, and it opens again as left")
    func keepsWhatWasDone() throws {
        var inbox = ChatInbox(.chats, now: now)
        let opened = inbox.open("c101")
        #expect(opened)
        inbox[conversation: "c101"]?.draft = "hi"
        inbox[conversation: "c101"]?.perform(.send, at: now)
        inbox[conversation: "c101"]?.draft = "see you"
        let row = try thread("c101", in: inbox)
        #expect(row.lastItem?.excerpt == Text(verbatim: "hi"))
        #expect(row.draft == Text(verbatim: "see you"))
        let reopened = inbox.open("c101")
        #expect(reopened)
        let again = try #require(inbox[conversation: "c101"])
        #expect(again.messages.last?.content == .text("hi"))
        #expect(again.draft == "see you")
        #expect(again.opening == nil, "read as it first opened, it opens at the newest")
    }

    /// The count of pictures sent from the sample's picker was the screen's, made afresh at each opening, while the
    /// conversation the inbox keeps outlived it: opened again, the picker handed over the pictures already sent.
    @Test("Each pick from the sample's picker hands over new pictures, also once the conversation opens again")
    func picksStayNew() throws {
        var inbox = ChatInbox(.chats, now: now)
        let opened = inbox.open("c101")
        #expect(opened)
        let first = try #require(inbox[conversation: "c101"]).nextPick
        #expect(first.map(\.id) == ["pick-1", "pick-2"])
        let party = try #require(inbox[conversation: "c101"]).party
        inbox[conversation: "c101"]?.sendPicked(MediaSend(picked: first, to: party).contents, at: now)
        #expect(inbox[conversation: "c101"]?.messages.last?.content == .album(["pick-1", "pick-2"]))
        let reopened = inbox.open("c101")
        #expect(reopened)
        let next = try #require(inbox[conversation: "c101"]).nextPick
        #expect(next.map(\.id) == ["pick-3", "pick-4"], "the pictures already sent aren't handed over again")
    }

    @Test("A row shows a draft only where the field holds words for a new message: not spaces, nor an edit")
    func draftShown() throws {
        var inbox = ChatInbox(.chats, now: now)
        let opened = inbox.open("c106")
        #expect(opened)
        inbox[conversation: "c106"]?.draft = "   "
        #expect(try thread("c106", in: inbox).draft == nil)
        inbox[conversation: "c106"]?.draft = " Tomorrow then "
        #expect(try thread("c106", in: inbox).draft == Text(verbatim: "Tomorrow then"))
        inbox[conversation: "c106"]?.perform(.send, at: now)
        let sent = try #require(inbox[conversation: "c106"]?.messages.last)
        inbox[conversation: "c106"]?.perform(.edit(sent.id), at: now)
        #expect(inbox[conversation: "c106"]?.draft == "Tomorrow then", "the field holds the words being changed")
        #expect(try thread("c106", in: inbox).draft == nil, "an edit isn't a draft")
    }

    @Test("Each state is shown in its phase; a failed load loads again", arguments: [
        (InboxState.chats, ContentPhase.loaded),
        (.unread, .loaded),
        (.archived, .loaded),
        (.empty, .empty),
        (.offline, .offline(lastUpdated: SampleChats.moment.addingTimeInterval(-5 * 60))),
        (.failed, .failed),
        (.loading, .loading)
    ])
    func phases(state: InboxState, phase: ContentPhase) {
        var inbox = ChatInbox(state, now: now)
        #expect(inbox.phase == phase)
        inbox.reload()
        if state == .failed {
            #expect(inbox.phase == .loaded)
        }
    }

    @Test(
        "Each state is drawn under its template's phase, and nothing written carries the conversations' words",
        arguments: InboxState.allCases
    )
    func states(state: InboxState) {
        let entries = PageChecks.entries(of: NavigationStack { InboxPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=\(Self.phase(of: state))"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    /// The phase each state's template appears in, as the log names it.
    private static func phase(of state: InboxState) -> String {
        switch state {
        case .chats, .unread, .groups, .editing, .archived: "loaded"
        case .empty: "empty"
        case .offline: "offline"
        case .failed: "failed"
        case .loading: "loading"
        }
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: InboxState.allCases)
    func draws(state: InboxState) throws {
        try PhoneScreen.expectDraws(InboxPage(state: state, now: now))
    }

    @Test("At the largest text size the inbox still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PhoneScreen.expectDraws(InboxPage(state: .chats, now: now).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: InboxPage(state: .chats, now: now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
