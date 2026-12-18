import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The inbox of conversations: pinned first then the newest, each row's marks, the filters, reading, pinning, muting,
/// archiving and deleting, opening a conversation, editing several at once, the archived ones, each state's phase,
/// what it writes, and its drawing in both directions and at the largest text size.
@MainActor
struct InboxPageTests {
    private let now = SampleChats.moment

    private func thread(_ id: String, in inbox: ChatInbox) throws -> ThreadSummary {
        try #require(inbox.threads.first { $0.id == id })
    }

    @Test("Pinned conversations come first, then the newest; archived ones stay out, counted on their own row")
    func order() {
        let inbox = ChatInbox(.chats, now: now)
        #expect(inbox.threads.map(\.id) == [
            "c101", "g201", "c110", "c103", "g203", "c104", "g202", "c106", "c107", "c108"
        ])
        #expect(inbox.archivedCount == 2)
        #expect(ChatInbox(.archived, now: now).threads.map(\.id) == ["c105", "g204"])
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
        #expect(!inbox.threads.contains { $0.id == "c106" })
        #expect(inbox.archivedCount == 3)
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

    @Test("Opening a conversation hands it over as it was, at its first unread item with its draft, and reads it")
    func opening() throws {
        var inbox = ChatInbox(.chats, now: now)
        let openedPriya = inbox.open("c101")
        let priya = try #require(openedPriya)
        #expect(ChatThread(priya).opening == ChatThread.unreadRow)
        #expect(try thread("c101", in: inbox).unreadCount == 0)
        let openedJoseph = inbox.open("c104")
        let joseph = try #require(openedJoseph)
        #expect(ChatThread(joseph).draft == "Can you send the trail map")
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
        other.startEditing()
        other.selection = ["c110"]
        other.deleteSelected()
        #expect(!other.threads.contains { $0.id == "c110" })
        #expect(!other.isEditing)
        other.startEditing()
        other.selection = ["c103"]
        other.endEditing()
        #expect(other.selection.isEmpty, "Done keeps nothing ticked")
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

    @Test("Each state is drawn under its template's phase, and nothing written carries the conversations' words",
          arguments: [
              (InboxState.chats, "appeared phase=loaded"),
              (.editing, "appeared phase=loaded"),
              (.archived, "appeared phase=loaded"),
              (.empty, "appeared phase=empty"),
              (.offline, "appeared phase=offline"),
              (.failed, "appeared phase=failed"),
              (.loading, "appeared phase=loading")
          ])
    func states(state: InboxState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { InboxPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: ListTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.chatWords)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: InboxState.allCases)
    func draws(state: InboxState) throws {
        try PageChecks.expectDraws(InboxPage(state: state, now: now))
    }

    @Test("At the largest text size the inbox still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(InboxPage(state: .chats, now: now).environment(\.dynamicTypeSize, .accessibility5))
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: InboxPage(state: .chats, now: now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
