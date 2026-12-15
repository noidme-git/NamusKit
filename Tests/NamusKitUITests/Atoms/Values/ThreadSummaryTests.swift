import Foundation
import Testing
@testable import NamusKitUI

struct ThreadSummaryTests {
    @Test("A conversation reads as unread with something unread, or when the person marked it so", arguments: [
        (0, false, false),
        (3, false, true),
        (0, true, true),
        (-2, false, false),
        (-2, true, true)
    ])
    func unread(count: Int, isMarkedUnread: Bool, isUnread: Bool) {
        let thread = ThreadSummary(id: "thread", title: "A", unreadCount: count, isMarkedUnread: isMarkedUnread)
        #expect(thread.isUnread == isUnread)
        #expect(thread.shownUnreadCount == max(count, 0))
    }

    @Test("A group's picture shows no presence, a member composing included: it's never online itself", arguments: [
        Presence.composing(.text),
        Presence.composing(.audio),
        Presence.online,
        Presence.recentlyActive,
        Presence.lastSeen(Date(timeIntervalSince1970: 1_000))
    ])
    func groupPresence(given: Presence) {
        let group = ThreadSummary(id: "group", title: "Family", isGroup: true, presence: given)
        #expect(group.avatarPresence == .hidden)
    }

    @Test("A conversation with one person shows their presence on the picture as it is")
    func personPresence() {
        let lastSeen = Presence.lastSeen(Date(timeIntervalSince1970: 1_000))
        #expect(ThreadSummary(id: "thread", title: "A", presence: lastSeen).avatarPresence == lastSeen)
        #expect(ThreadSummary(id: "thread", title: "A", presence: .online).avatarPresence == .online)
        let typing = ThreadSummary(id: "thread", title: "A", presence: .composing(.text))
        #expect(typing.avatarPresence == .composing(.text))
    }

    @Test("The avatar's colour comes from the identifier unless the app gives a seed")
    func colorSeed() {
        #expect(ThreadSummary(id: "thread", title: "A").colorSeed == "thread")
        #expect(ThreadSummary(id: "thread", title: "A", colorSeed: "person").colorSeed == "person")
    }

    @Test("A new conversation's summary is quiet: nothing unread, muted, pinned or shown about presence")
    func defaults() {
        let thread = ThreadSummary(id: "thread", title: "A")
        #expect(thread.lastItem == nil)
        #expect(thread.draft == nil)
        #expect(!thread.isUnread)
        #expect(!thread.mentionsYou && !thread.isMuted && !thread.isPinned && !thread.isGroup)
        #expect(thread.presence == .hidden)
    }

    @Test("A last item is words, with no author or status, unless the app says otherwise")
    func lastItemDefaults() {
        let item = ThreadSummary.LastItem(date: Date(timeIntervalSince1970: 1_000))
        #expect(item.kind == .text)
        #expect(item.excerpt == nil && item.author == nil && item.status == nil)
    }
}
