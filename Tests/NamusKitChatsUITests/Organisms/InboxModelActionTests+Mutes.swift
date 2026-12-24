import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitNotifications
import Testing

/// Mutes from the inbox: a conversation's for a length the person chooses, a person's over every conversation with
/// them, and a timed mute shown ended at its end.
extension InboxModelActionTests {
    @Test func aTimedMuteShowsUntilItEndsWithoutTheServiceSayingSo() async throws {
        let (inbox, chats) = try await started()
        let eightHours = Duration.seconds(8 * 60 * 60)
        try await inbox.mute(chats[0].id, for: .eightHours)
        #expect(inbox.rows[0].summary.isMuted)
        #expect(inbox.rows[0].muteEnd == testStart.addingTimeInterval(8 * 60 * 60))
        #expect(world.store.muteEnd(of: chats[0].id) == testStart.addingTimeInterval(8 * 60 * 60))

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: eightHours - .seconds(1))
        #expect(inbox.rows[0].summary.isMuted)
        world.clock.advance(by: .seconds(1))
        #expect(await eventually { !inbox.rows[0].summary.isMuted })
        #expect(inbox.rows[0].muteEnd == nil)
    }

    @Test func aMuteForAWeekAndOneOfNoTime() async throws {
        let (inbox, chats) = try await started()
        try await inbox.mute(chats[1].id, for: .oneWeek)
        #expect(inbox.rows[1].muteEnd == testStart.addingTimeInterval(7 * 24 * 60 * 60))
        try await inbox.mute(chats[1].id, for: MuteLength(.zero))
        #expect(!inbox.rows[1].summary.isMuted)
        #expect(world.store.muteEnd(of: chats[1].id) == nil)
    }

    @Test func aPersonsMuteCoversEveryConversationWithThemButNoGroup() async throws {
        let ana = world.direct(with: Cast.ana)
        let bike = world.direct(with: Cast.ana, about: Sample.subject("bike"))
        let team = world.group("team", with: [Cast.ana, Cast.ben])
        let ben = world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        func isMuted(_ id: ConversationRecord.ID) -> Bool? {
            inbox.rows.first { $0.id == id }?.summary.isMuted
        }

        try await inbox.mute(Cast.ana, for: .oneWeek)
        #expect([ana, bike, team, ben].map { isMuted($0.id) } == [true, true, false, false])
        #expect(world.store.muteEnd(of: Cast.ana) == testStart.addingTimeInterval(7 * 24 * 60 * 60))

        try await inbox.unmute(Cast.ana)
        #expect([ana, bike, team, ben].map { isMuted($0.id) } == [false, false, false, false])
        #expect(world.store.muteEnd(of: Cast.ana) == nil)
    }

    @Test func theLaterOfAConversationsMuteAndItsPersonsShows() async throws {
        let (inbox, chats) = try await started()
        try await inbox.mute(chats[0].id, for: .eightHours)
        try await inbox.mute(Cast.ana, for: .oneWeek)
        #expect(inbox.rows[0].muteEnd == testStart.addingTimeInterval(7 * 24 * 60 * 60))
        try await inbox.mute(chats[0].id)
        #expect(inbox.rows[0].muteEnd == .distantFuture)
    }

    @Test func unmutingARowMutedThroughItsPersonUnmutesThePerson() async throws {
        let (inbox, chats) = try await started()
        world.store.muteElsewhere(Cast.ana)
        #expect(await eventually { inbox.rows[0].summary.isMuted })

        try await inbox.unmute(chats[0].id)
        #expect(!inbox.rows[0].summary.isMuted)
        #expect(world.store.muteEnd(of: Cast.ana) == nil)
    }

    @Test func aMuteOnAPersonTheServiceRefusesIsAnError() async throws {
        let (inbox, _) = try await started()
        world.store.fail([.mutePerson, .unmutePerson])
        await #expect(throws: InboxError.storageFailed) { try await inbox.mute(Cast.ana) }
        await #expect(throws: InboxError.storageFailed) { try await inbox.unmute(Cast.ana) }
        #expect(!inbox.rows[0].summary.isMuted)
    }
}
