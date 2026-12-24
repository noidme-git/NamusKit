import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitNotifications
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

extension ContactProfileModelTests {
    // MARK: Muting

    @Test("A mute for a while ends on time")
    func muteForAWhile() async throws {
        let profile = try await adasProfile()
        try await profile.mute(for: .eightHours)
        let end = world.clock.date + 8 * 60 * 60
        #expect(profile.muteEnd == end)
        #expect(profile.isMuted)
        #expect(world.mutes.muteEnd(for: PersonID(Cast.ada.id)) == end)

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(8 * 60 * 60))
        #expect(await eventually { profile.isMuted == false })
    }

    @Test("A mute without an end lasts until unmuted")
    func muteForever() async throws {
        let profile = try await adasProfile()
        try await profile.mute()
        #expect(profile.muteEnd == .distantFuture)
        #expect(world.clock.sleeperCount == 0)
        try await profile.unmute()
        #expect(profile.isMuted == false)
        #expect(world.mutes.isMuted(PersonID(Cast.ada.id)) == false)
    }

    /// The profile mutes the person in the app's one mute list, so the notifications about them follow it, whatever
    /// their conversation.
    @Test("A mute from the profile covers every notification about the person")
    func muteCoversTheirNotifications() async throws {
        let profile = try await adasProfile()
        try await profile.mute(for: .oneWeek)

        let aboutAda = NotificationContent(title: "Ada", threadIdentifier: "any-thread", person: PersonID(Cast.ada.id))
        let aboutBob = NotificationContent(title: "Bob", threadIdentifier: "any-thread", person: PersonID(Cast.bob.id))
        #expect(world.mutes.effect(on: aboutAda) == .holdBack)
        #expect(world.mutes.effect(on: aboutBob) == .deliver)
    }

    @Test("A mute set before shows when the profile starts")
    func existingMute() async throws {
        try world.mutes.mute(PersonID(Cast.ada.id), for: MuteLength(.seconds(3_600)))
        let profile = try await adasProfile()
        #expect(profile.muteEnd == testStartDate + 3_600)
    }

    @Test("Mutes that can't be saved leave the mute as it was")
    func muteFailure() async throws {
        let profile = try await adasProfile()
        world.muteFiles.fail([.save, .remove], with: TestFailure())
        await #expect(throws: ContactsUIError.storageFailed) { try await profile.mute() }
        #expect(profile.isMuted == false)
        await #expect(throws: ContactsUIError.storageFailed) { try await profile.unmute() }
    }

    @Test("Mutes that can't be read leave the profile unmuted, and loaded")
    func muteUnreadable() async throws {
        try world.mutes.mute(PersonID(Cast.ada.id))
        world.muteFiles.fail([.load], with: TestFailure())
        let profile = try await adasProfile()
        #expect(profile.hasLoaded)
        #expect(profile.isMuted == false)
    }

    @Test("Without the app's mutes, nobody can be muted, and saying so is a refusal")
    func noMutes() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let profile = world.profile(of: Cast.ada, keepsMutes: false)
        await profile.start()
        #expect(profile.hasLoaded)
        #expect(profile.canMute == false)
        #expect(profile.isMuted == false)
        await #expect(throws: ContactsUIError.mutingUnavailable) { try await profile.mute() }
        await #expect(throws: ContactsUIError.mutingUnavailable) { try await profile.unmute() }
    }

    @Test("A mute for no time, or less, unmutes at once", arguments: [Duration.zero, .seconds(-60)])
    func muteForNoTime(_ duration: Duration) async throws {
        let profile = try await adasProfile()
        #expect(profile.canMute)
        try await profile.mute()

        try await profile.mute(for: MuteLength(duration))

        #expect(profile.isMuted == false)
        #expect(world.mutes.isMuted(PersonID(Cast.ada.id)) == false)
        #expect(world.clock.sleeperCount == 0)
    }

    @Test("Muting again replaces the mute, and its end")
    func muteAgain() async throws {
        let profile = try await adasProfile()
        try await profile.mute(for: .oneWeek)
        try await profile.mute(for: MuteLength(.seconds(600)))
        #expect(profile.muteEnd == world.clock.date + 600)
        #expect(world.mutes.muteEnd(for: PersonID(Cast.ada.id)) == world.clock.date + 600)
    }
}
