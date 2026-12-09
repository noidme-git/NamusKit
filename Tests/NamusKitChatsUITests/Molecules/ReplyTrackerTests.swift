import Foundation
import NamusKitIdentity
import NamusKitMessaging
import Testing
@testable import NamusKitChatsUI

/// Finding conversations with an unread reply to the person, reading again only those that changed.
struct ReplyTrackerTests {
    let chat = Conversation(with: Cast.ana)
    let other = Conversation(with: Cast.ben)

    @Test func everyUnreadConversationIsCheckedAtFirst() {
        var tracker = ReplyTracker()
        let summaries = [Sample.summary(chat, unread: 2), Sample.summary(other, unread: 0)]
        let toCheck = tracker.conversationsToCheck(in: summaries)
        #expect(toCheck.map(\.id) == [chat.id])
    }

    @Test func aConversationIsCheckedAgainOnlyOnceItChanges() {
        var tracker = ReplyTracker()
        let last = Sample.incoming("hi", in: chat.id, from: Cast.ana, at: 1)
        let summary = Sample.summary(chat, last: last, unread: 1)
        tracker.record(true, for: summary)
        let unchanged = tracker.conversationsToCheck(in: [summary])
        #expect(unchanged.isEmpty)
        #expect(tracker.conversationsWithReplies == [chat.id])

        let newer = Sample.incoming("again", in: chat.id, from: Cast.ana, at: 2)
        let newerMessage = tracker.conversationsToCheck(in: [Sample.summary(chat, last: newer, unread: 2)])
        #expect(newerMessage.count == 1)
        let moreUnread = tracker.conversationsToCheck(in: [Sample.summary(chat, last: last, unread: 3)])
        #expect(moreUnread.count == 1)
    }

    @Test func aConversationReadOrGoneIsForgotten() {
        var tracker = ReplyTracker()
        let summary = Sample.summary(chat, unread: 1)
        tracker.record(true, for: summary)
        _ = tracker.conversationsToCheck(in: [Sample.summary(chat, unread: 0)])
        #expect(tracker.conversationsWithReplies.isEmpty)

        tracker.record(true, for: summary)
        _ = tracker.conversationsToCheck(in: [])
        #expect(tracker.conversationsWithReplies.isEmpty)

        tracker.record(true, for: summary)
        tracker.forget(chat.id)
        #expect(tracker.conversationsWithReplies.isEmpty)
    }

    @Test func unreadMessagesAreOthersNotReadAndNotDeleted() {
        let messages = [
            Sample.incoming("new", in: chat.id, from: Cast.ana, at: 1, id: "new"),
            Sample.incoming("seen", in: chat.id, from: Cast.ana, at: 2, isRead: true),
            Sample.incoming("", in: chat.id, from: Cast.ana, at: 3, isDeleted: true),
            Sample.outgoing("mine", in: chat.id, to: [Cast.ana], at: 4),
        ]
        #expect(ReplyTracker.unread(in: messages).map(\.id.rawValue) == ["new"])
    }

    @Test func aReplyCountsOnlyToThePersonsOwnMessageInTheConversation() {
        let mine = Sample.outgoing("Lunch?", in: chat.id, to: [Cast.ana], at: 1, id: "mine")
        let theirs = Sample.incoming("Sure", in: chat.id, from: Cast.ana, at: 2, id: "theirs")
        let elsewhere = Sample.outgoing("Other", in: other.id, to: [Cast.ben], at: 1, id: "elsewhere")
        let replyToMine = Sample.incoming("Yes!", in: chat.id, from: Cast.ana, at: 3, replyingTo: mine.id)
        let replyToTheirs = Sample.incoming("Also", in: chat.id, from: Cast.ana, at: 3, replyingTo: theirs.id)
        let replyElsewhere = Sample.incoming("Odd", in: chat.id, from: Cast.ana, at: 3, replyingTo: elsewhere.id)
        let plain = Sample.incoming("Plain", in: chat.id, from: Cast.ana, at: 3)

        #expect(ReplyTracker.repliesToYou(unread: [plain, replyToMine], quoted: [mine], in: chat.id))
        #expect(!ReplyTracker.repliesToYou(unread: [replyToTheirs], quoted: [theirs], in: chat.id))
        #expect(!ReplyTracker.repliesToYou(unread: [replyElsewhere], quoted: [elsewhere], in: chat.id))
        #expect(!ReplyTracker.repliesToYou(unread: [plain], quoted: [], in: chat.id))
    }

    @Test func theWindowCoversTheUnreadAndAFewMoreUpToALimit() {
        #expect(ReplyTracker.window(for: 1) == 21)
        #expect(ReplyTracker.window(for: -3) == 20)
        #expect(ReplyTracker.window(for: 10_000) == ReplyTracker.maximumWindow)
    }
}
