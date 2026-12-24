import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

extension ContactProfileModelTests {
    // MARK: Requests

    @Test("A request's profile accepts it: they become a contact, and the acceptance is handed over")
    func acceptRequest() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()
        #expect(profile.person?.relationship == .requestReceived)

        try await profile.acceptRequest()

        #expect(profile.isContact)
        #expect(profile.person?.relationship == .contact)
        #expect(world.delivery.messages.map(\.recipient) == [Cast.cleo.publicIdentity])
    }

    @Test("A request's profile declines it, and nobody is told")
    func declineRequest() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()

        try await profile.declineRequest()

        #expect(profile.person == nil)
        #expect(world.delivery.messages.isEmpty)
        await #expect(throws: ContactsUIError.notFound) { try await profile.declineRequest() }
    }

    @Test("A request sent shows on their profile, which resends it and takes it back")
    func sentRequest() async throws {
        _ = world.otherStore(of: Cast.dev, name: "Dev")
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        let profile = world.profile(of: Cast.dev)
        await profile.start()
        #expect(profile.person?.relationship == .requestSent)

        try await profile.resendRequest()
        #expect(world.delivery.messages.map(\.recipient) == [Cast.dev.publicIdentity])

        try await profile.cancelRequest()
        #expect(profile.person == nil)
        await #expect(throws: ContactsUIError.notFound) { try await profile.resendRequest() }
    }

    @Test("A request goes from the profile once its time is up")
    func requestExpires() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(3_600)))
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()
        #expect(profile.person?.relationship == .requestReceived)

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(3_600) + RequestExpiryWait.margin)
        #expect(await eventually { profile.person == nil })
    }

    // MARK: Starting and stopping

    @Test("A start that a stop overtakes while it reads the store follows nothing, and shows nothing")
    func stopWhileReading() async throws {
        let gate = GatedFileStore()
        let world = World(base: gate)
        try await world.addContactToFile(makeContact(Cast.ada, name: "Ada"))
        gate.holdNextLoad()
        let profile = world.profile(of: Cast.ada)

        let starting = Task { await profile.start() }
        await gate.waitForHeldLoad()
        profile.stop()
        gate.release()
        await starting.value

        #expect(profile.feed.isFollowing == false)
        #expect(profile.hasLoaded == false)
        #expect(profile.person == nil)
    }
}
