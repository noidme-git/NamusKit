import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

extension InviteModelTests {
    // MARK: A card

    @Test("A card someone passed on is received as a stranger's, never in person, and asks with a plain request")
    func receiveCard() async throws {
        let dev = world.otherStore(of: Cast.dev, name: "Dev")
        let invites = world.invites()
        let card = ContactCard(publicIdentity: Cast.dev.publicIdentity, profile: Profile(name: "Dev"))

        try await invites.receive(ContactCard(rawRepresentation: card.rawRepresentation))

        let received = try #require(invites.received)
        #expect(received.id == Cast.dev.id)
        #expect(received.invite == nil)
        #expect(received.isInPerson == false)
        #expect(received.person.relationship == .stranger)
        #expect(received.person.name == Cast.dev.id.formatted(.short))
        #expect(received.person.claimedName == "Dev")

        try await invites.sendRequest()
        #expect(invites.received?.person.relationship == .requestSent)
        let message = try #require(world.delivery.messages.first)
        guard case .requestReceived(let request) = try await dev.receive(message.data) else {
            Issue.record("The request didn't reach Dev")
            return
        }
        #expect(request.invite == nil)
    }

    @Test("A card with a contact's name and other keys carries a notice")
    func receiveLookalikeCard() async throws {
        try await world.addContact(Cast.ada, name: "Ada Lovelace")
        let invites = world.invites()
        let card = ContactCard(publicIdentity: Cast.eve.publicIdentity, profile: Profile(name: "Ada Lovelace"))
        try await invites.receive(card)
        #expect(invites.received?.person.notice?.reason == .looksLikeContact)
        #expect(invites.received?.person.notice?.contactID == Cast.ada.id)
    }

    @Test("The person's own card is refused")
    func receiveOwnCard() async {
        let invites = world.invites()
        let own = ContactCard(publicIdentity: Cast.person.publicIdentity, profile: Profile(name: "Me"))
        await #expect(throws: ContactsUIError.ownIdentity) { try await invites.receive(own) }
        #expect(invites.received == nil)
    }

    // MARK: Policy

    @Test("A new policy's lifetimes go into the links made after it")
    func policyChange() throws {
        let invites = world.invites()
        invites.policy.linkLifetime = .seconds(60)
        #expect(try invites.makeLink().expirationDate == world.clock.date + 60)
    }
}
