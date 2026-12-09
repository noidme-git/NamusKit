import NamusKitMessaging
import Testing
@testable import NamusKitChatUI

/// The unread line goes above the first unread message from someone else, counting what the store counts.
struct UnreadDividerTests {
    @Test("Nothing unread places no line")
    func nothingUnread() {
        #expect(UnreadDivider(in: [incoming("Read", isRead: true), outgoing("Mine")], unreadCount: 0) == nil)
        #expect(UnreadDivider(in: [], unreadCount: 0) == nil)
    }

    @Test("The line goes above the oldest unread message from someone else")
    func firstUnread() {
        let messages = [
            incoming("Read", id: "a", isRead: true),
            outgoing("Mine", id: "b"),
            incoming("New", id: "c"),
            outgoing("Mine again", id: "d"),
            incoming("Newer", id: "e")
        ]
        let divider = UnreadDivider(in: messages, unreadCount: 2)
        #expect(divider?.firstUnread == id("c"))
        #expect(divider?.count == 2)
    }

    @Test("A deleted message doesn't hold the line")
    func deletedSkipped() {
        let messages = [incoming("", id: "gone", isDeleted: true), incoming("Here", id: "here")]
        #expect(UnreadDivider(in: messages, unreadCount: 1)?.firstUnread == id("here"))
    }

    @Test("The store's count covers unread messages beyond the page")
    func storeCountsMore() {
        #expect(UnreadDivider(in: [incoming("Only one shown", id: "a")], unreadCount: 600)?.count == 600)
    }

    @Test("The page's count wins when a message came between the two reads")
    func pageCountsMore() {
        let messages = [incoming("One", id: "a"), incoming("Two", id: "b"), incoming("Three", id: "c")]
        #expect(UnreadDivider(in: messages, unreadCount: 2)?.count == 3)
    }
}
