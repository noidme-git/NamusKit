import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

@MainActor
@Suite("What the contact list does", .timeLimit(.minutes(1)))
struct ContactListModelActionTests {
    let world = World()

    /// A list started on a request from Cleo.
    func listWithRequest() async throws -> ContactListModel {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let list = world.list()
        await list.start()
        return list
    }

    // MARK: Requests

    @Test("Accepting makes them a contact at once, and hands the acceptance over, which reaches them")
    func accept() async throws {
        let list = try await listWithRequest()

        try await list.accept(Cast.cleo.id)

        #expect(list.receivedRequests.isEmpty)
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.cleo.id])
        let reply = try #require(world.delivery.messages.first)
        #expect(world.delivery.messages.count == 1)
        #expect(reply.recipient == Cast.cleo.publicIdentity)
        guard case .contactAdded(let contact, _) = try await world.deliver(reply) else {
            Issue.record("The acceptance didn't make the person Cleo's contact")
            return
        }
        #expect(contact.id == Cast.person.id)
    }

    @Test("Accepting a request that's gone is refused, and nothing is handed over")
    func acceptGone() async throws {
        let list = try await listWithRequest()
        await #expect(throws: PeopleError.notFound) { try await list.accept(Cast.dev.id) }
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("An acceptance that can't be handed over still makes them a contact, and says so")
    func acceptUndelivered() async throws {
        let list = try await listWithRequest()
        world.delivery.fail()

        await #expect(throws: PeopleError.deliveryFailed) { try await list.accept(Cast.cleo.id) }

        #expect(list.receivedRequests.isEmpty)
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.cleo.id])
    }

    @Test("A store that can't save keeps the request waiting")
    func acceptUnsaved() async throws {
        let list = try await listWithRequest()
        world.files.fail([.save], with: TestFailure())

        await #expect(throws: PeopleError.storageFailed) { try await list.accept(Cast.cleo.id) }

        #expect(list.receivedRequests.map(\.id) == [Cast.cleo.id])
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("Declining takes the request away and tells nobody")
    func decline() async throws {
        let list = try await listWithRequest()
        try await list.decline(Cast.cleo.id)
        #expect(list.receivedRequests.isEmpty)
        #expect(list.sections.isEmpty)
        #expect(world.delivery.messages.isEmpty)
        await #expect(throws: PeopleError.notFound) { try await list.decline(Cast.cleo.id) }
    }

    @Test("Taking back a request sent removes it")
    func cancelRequest() async throws {
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        let list = world.list()
        await list.start()

        try await list.cancelRequest(to: Cast.dev.id)

        #expect(list.sentRequests.isEmpty)
        await #expect(throws: PeopleError.notFound) { try await list.cancelRequest(to: Cast.dev.id) }
    }

    @Test("Resending hands the same request over again, which reaches them as a request")
    func resend() async throws {
        _ = world.otherStore(of: Cast.dev, name: "Dev")
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        let list = world.list()
        await list.start()

        try await list.resendRequest(to: Cast.dev.id)

        #expect(list.sentRequests.map(\.id) == [Cast.dev.id])
        let message = try #require(world.delivery.messages.first)
        #expect(message.recipient == Cast.dev.publicIdentity)
        guard case .requestReceived(let request) = try await world.deliver(message) else {
            Issue.record("The request didn't reach Dev")
            return
        }
        #expect(request.id == Cast.person.id)
    }

    @Test("Resending to someone not asked is refused")
    func resendUnknown() async throws {
        let list = world.list()
        await list.start()
        await #expect(throws: PeopleError.notFound) { try await list.resendRequest(to: Cast.dev.id) }
        #expect(world.delivery.messages.isEmpty)
    }

    // MARK: People

    @Test("Blocking a contact moves them among the blocked; unblocking brings them back")
    func blockAndUnblock() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let list = world.list()
        await list.start()

        try await list.block(Cast.ada.id)
        #expect(list.sections.isEmpty)
        #expect(list.blockedPeople.map(\.id) == [Cast.ada.id])

        try await list.unblock(Cast.ada.id)
        #expect(list.blockedPeople.isEmpty)
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.ada.id])
    }

    @Test("Blocking someone who sent a request ends it")
    func blockRequest() async throws {
        let list = try await listWithRequest()
        try await list.block(Cast.cleo.id)
        #expect(list.receivedRequests.isEmpty)
        #expect(list.blockedPeople.map(\.id) == [Cast.cleo.id])
    }

    @Test("The person can't block themselves")
    func blockSelf() async throws {
        let list = world.list()
        await list.start()
        await #expect(throws: PeopleError.ownIdentity) { try await list.block(Cast.person.id) }
    }

    @Test("A full block list refuses another")
    func blockListFull() async throws {
        let world = World(limits: ContactStore.Limits(maximumBlockedIDs: 1))
        let list = world.list()
        await list.start()
        try await list.block(Cast.ada.id)
        await #expect(throws: PeopleError.blockListFull) { try await list.block(Cast.bob.id) }
        #expect(list.blockedPeople.map(\.id) == [Cast.ada.id])
    }

    @Test("Removing a contact takes them off the list")
    func remove() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.addContact(Cast.bob, name: "Bob")
        let list = world.list()
        await list.start()

        try await list.remove(Cast.ada.id)

        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.bob.id])
        #expect(list.contactCount == 1)
    }

    @Test("Actions work before the list starts, and show their change")
    func actionsBeforeStart() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let list = world.list()
        try await list.accept(Cast.cleo.id)
        #expect(list.sections.flatMap(\.people).map(\.id) == [Cast.cleo.id])
    }
}
