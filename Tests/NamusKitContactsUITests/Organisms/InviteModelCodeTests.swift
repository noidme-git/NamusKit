import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

@MainActor
@Suite("Invites: a code on the screen", .timeLimit(.minutes(1)))
struct InviteModelCodeTests {
    let world = World()

    /// A policy that accepts the requests that come with the code on the screen.
    let accepting = InvitePolicy(acceptsRequestsFromShownCode: true)

    /// The invite of the code on the screen now.
    func shownInvite(_ invites: InviteModel) throws -> Invite {
        try #require(invites.code.link?.invite)
    }

    @Test("A code shows for the policy's code lifetime, signed by the person")
    func showCode() async throws {
        let invites = world.invites()
        await invites.startShowingCode()

        #expect(invites.isShowingCode)
        let invite = try shownInvite(invites)
        #expect(invites.code.isReady)
        #expect(invite.publicIdentity == Cast.person.publicIdentity)
        #expect(invite.expirationDate == world.clock.date + 5 * 60)
        #expect(invites.codeError == nil)
    }

    @Test("A code that expires gives way to a new one")
    func renewOnExpiry() async throws {
        let invites = world.invites(policy: InvitePolicy(codeLifetime: .seconds(60)))
        await invites.startShowingCode()
        let first = try shownInvite(invites)

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        #expect(await eventually { invites.code.link?.id != first.id })

        let second = try shownInvite(invites)
        #expect(invites.code.isReady)
        #expect(second.expirationDate == first.expirationDate + 60)
    }

    @Test("By default, a request with the code waits for the person's answer")
    func noAutomaticAcceptance() async throws {
        let invites = world.invites()
        await invites.startShowingCode()
        #expect(invites.feed.isFollowing == false)

        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: try shownInvite(invites))
        let snapshot = try await world.store.snapshot()
        #expect(snapshot.requests.map(\.id) == [Cast.dev.id])
    }

    @Test("When the app accepts them, someone who scans the code becomes a contact at once, and the code is used up")
    func acceptFromCode() async throws {
        let invites = world.invites(policy: accepting)
        await invites.startShowingCode()
        let code = try shownInvite(invites)

        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: code, inPerson: true)
        // The acceptance is handed over after the person shows as added.
        #expect(await eventually { world.delivery.messages.isEmpty == false })

        #expect(invites.recentlyAdded?.id == Cast.dev.id)
        #expect(invites.recentlyAdded?.relationship == .contact)
        #expect(invites.recentlyAdded?.notice == nil)
        #expect(try await world.store.load(Cast.dev.id) != nil)
        #expect(invites.code.link?.id != code.id)
        #expect(invites.code.isReady)
        #expect(invites.codeError == nil)
        #expect(world.delivery.messages.count == 1)
        let reply = try #require(world.delivery.messages.first)
        #expect(reply.recipient == Cast.dev.publicIdentity)
        guard case .contactAdded(let contact, _) = try await world.deliver(reply) else {
            Issue.record("The acceptance didn't make the person Dev's contact")
            return
        }
        #expect(contact.isVerified)
    }

    @Test("A request with the code whose name is like a contact's isn't accepted: it waits with its notice")
    func lookalikeWaits() async throws {
        try await world.addContact(Cast.ada, name: "Mum")
        let list = world.list()
        await list.start()
        let invites = world.invites(policy: accepting)
        await invites.startShowingCode()
        let code = try shownInvite(invites)

        try await world.receiveRequest(from: Cast.eve, name: "Mum", using: code)
        #expect(await eventually { invites.code.link?.id != code.id })
        #expect(await eventually { list.receivedRequests.count == 1 })

        #expect(invites.recentlyAdded == nil)
        #expect(try await world.store.load(Cast.eve.id) == nil)
        #expect(world.delivery.messages.isEmpty)
        let request = try #require(list.receivedRequests.first)
        #expect(request.id == Cast.eve.id)
        #expect(request.notice?.reason == .looksLikeContact)
        #expect(request.notice?.contactID == Cast.ada.id)
    }

    @Test("A code is used once: a second request with it waits for an answer")
    func codeUsedOnce() async throws {
        let invites = world.invites(policy: accepting)
        await invites.startShowingCode()
        let first = try shownInvite(invites)

        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: first)
        #expect(await eventually { invites.recentlyAdded?.id == Cast.dev.id })
        let second = try shownInvite(invites)

        try await world.receiveRequest(from: Cast.eve, name: "Eve", using: first)
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo", using: second)
        #expect(await eventually { invites.recentlyAdded?.id == Cast.cleo.id })

        let snapshot = try await world.store.snapshot()
        #expect(snapshot.requests.map(\.id) == [Cast.eve.id])
        #expect(Set(snapshot.contacts.map(\.id)) == [Cast.dev.id, Cast.cleo.id])
    }

    @Test("An acceptance from the code that can't be handed over still adds them, and says so")
    func acceptUndelivered() async throws {
        let invites = world.invites(policy: accepting)
        await invites.startShowingCode()
        world.delivery.fail()

        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: try shownInvite(invites))
        #expect(await eventually { invites.codeError != nil })

        #expect(invites.codeError == .deliveryFailed)
        #expect(invites.recentlyAdded?.id == Cast.dev.id)
        #expect(try await world.store.load(Cast.dev.id) != nil)
    }

    @Test("Putting the code away clears it and stops accepting")
    func stopShowing() async throws {
        let invites = world.invites(policy: accepting)
        await invites.startShowingCode()
        let code = try shownInvite(invites)

        invites.stopShowingCode()

        #expect(invites.isShowingCode == false)
        #expect(invites.code == .notMade)
        #expect(invites.feed.isFollowing == false)
        #expect(invites.unusedCodes.isEmpty)
        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: code)
        #expect(try await world.store.snapshot().requests.map(\.id) == [Cast.dev.id])
        invites.stopShowingCode()
    }

    @Test("Starting to show a code while one shows changes nothing")
    func startTwice() async throws {
        let invites = world.invites()
        await invites.startShowingCode()
        let code = try shownInvite(invites)
        await invites.startShowingCode()
        #expect(try shownInvite(invites) == code)
    }

    @Test("A code still shows when the contacts can't be read, says its requests wait, and tries again with the next")
    func unreadableStore() async throws {
        world.files.fail([.load], with: TestFailure())
        let policy = InvitePolicy(codeLifetime: .seconds(60), acceptsRequestsFromShownCode: true)
        let invites = world.invites(policy: policy)
        await invites.startShowingCode()
        #expect(invites.code.isReady)
        #expect(invites.feed.isFollowing == false)
        #expect(invites.codeError == .storageFailed)

        world.files.stopFailing()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        #expect(await eventually { invites.codeError == nil })
        #expect(invites.feed.isFollowing)
    }

    @Test("Turning acceptance on while a code shows follows the store; turning it off stops")
    func policyWhileShowing() async throws {
        let invites = world.invites()
        await invites.startShowingCode()
        #expect(invites.feed.isFollowing == false)

        invites.policy.acceptsRequestsFromShownCode = true
        try await world.receiveRequest(from: Cast.dev, name: "Dev", using: try shownInvite(invites))
        #expect(await eventually { invites.recentlyAdded?.id == Cast.dev.id })

        invites.policy.acceptsRequestsFromShownCode = false
        #expect(invites.feed.isFollowing == false)
    }
}
