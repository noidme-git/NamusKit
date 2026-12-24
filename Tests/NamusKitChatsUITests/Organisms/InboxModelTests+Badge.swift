import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitNotifications
import Testing

/// A muted chat leaves the badge, whether it's muted on its own or through its person, and keeps its own count on its
/// row; a reply to the person still counts.
extension InboxModelTests {
    @Test func aChatMutedOnItsOwnOrThroughItsPersonLeavesTheBadgeAndKeepsItsCount() async throws {
        let ana = world.direct(with: Cast.ana)
        let ben = world.direct(with: Cast.ben)
        let cleo = world.direct(with: Cast.cleo)
        for (offset, (chat, person)) in [(ana, Cast.ana), (ben, Cast.ben), (cleo, Cast.cleo)].enumerated() {
            try await world.receive("One", in: chat, from: person, at: TimeInterval(offset))
            try await world.receive("Two", in: chat, from: person, at: TimeInterval(offset) + 0.5)
        }
        let inbox = world.inbox()
        await inbox.start()
        func unread(_ chat: ConversationRecord) -> Int? {
            inbox.rows.first { $0.id == chat.id }?.summary.unreadCount
        }
        #expect(inbox.badgeCount == 3)

        // Each change shows at once, and the service's lists, which may come after it, confirm it.
        try await inbox.mute(ana.id, for: .eightHours)
        #expect(await eventually { inbox.badgeCount == 2 })
        try await inbox.mute(Cast.ben)
        #expect(await eventually { inbox.badgeCount == 1 })
        #expect([ana, ben, cleo].map(unread) == [2, 2, 2])

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(8 * 60 * 60))
        #expect(await eventually { inbox.badgeCount == 2 })
        try await inbox.unmute(Cast.ben)
        #expect(await eventually { inbox.badgeCount == 3 })
    }

    @Test func aReplyToThePersonCountsInAGroupWhoseMembersAreMuted() async throws {
        let team = world.group("team", with: [Cast.ana, Cast.ben])
        let mine = try await world.send("Lunch?", in: team, at: 1, id: "mine")
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.mute(team.id, for: .oneWeek)
        try await inbox.mute(Cast.ana)
        try await world.receive("Plain", in: team, from: Cast.ben, at: 2)
        #expect(await eventually { inbox.rows.first?.summary.unreadCount == 1 })
        #expect(inbox.badgeCount == 0)

        try await world.receive("Yes!", in: team, from: Cast.ana, at: 3, replyingTo: mine.key.id)
        #expect(await eventually { inbox.rows.first?.summary.mentionsYou == true })
        #expect(inbox.badgeCount == 1)
        #expect(inbox.rows.first?.summary.unreadCount == 2)
    }
}
