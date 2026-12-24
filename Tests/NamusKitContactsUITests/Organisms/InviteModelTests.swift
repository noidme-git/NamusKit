import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

@MainActor
@Suite("Invites: a link, and someone else's", .timeLimit(.minutes(1)))
struct InviteModelTests {
    let world = World()

    // MARK: A link

    @Test("A link carries the person's signed invite and profile, for the policy's link lifetime")
    func makeLink() throws {
        let invites = world.invites()
        let link = try invites.makeLink()

        #expect(invites.link == .ready(link))
        #expect(link.invite.publicIdentity == Cast.person.publicIdentity)
        #expect(link.invite.profile.name == "Me")
        #expect(link.expirationDate == world.clock.date + 7 * 24 * 60 * 60)
        #expect(try world.format.decode(link.url, at: world.clock.date) == link.invite)
    }

    @Test("A new link takes the place of the one before")
    func newLink() throws {
        let invites = world.invites()
        let first = try invites.makeLink()
        let second = try invites.makeLink()
        #expect(first.id != second.id)
        #expect(invites.link.link == second)
    }

    @Test("A link shows expired once its time is up")
    func linkExpires() async throws {
        let invites = world.invites(policy: InvitePolicy(linkLifetime: .seconds(60)))
        let link = try invites.makeLink()

        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        #expect(await eventually { invites.link == .expired(link) })
        #expect(invites.link.timeRemaining(at: world.clock.date) == .zero)
    }

    @Test("A new profile goes into the links made after it")
    func profileChange() throws {
        let invites = world.invites()
        invites.profile = Profile(name: "Me, again")
        #expect(try invites.makeLink().invite.profile.name == "Me, again")
    }

    // MARK: Receiving someone's invite

    @Test("Someone's invite is received as a stranger's, by their fingerprint, with the name they gave apart")
    func openStranger() async throws {
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.dev, name: "Dev"))

        let received = try #require(invites.received)
        #expect(received.person.id == Cast.dev.id)
        #expect(received.person.name == Cast.dev.id.formatted(.short))
        #expect(received.person.claimedName == "Dev")
        #expect(received.person.relationship == .stranger)
        #expect(received.person.notice == nil)
        #expect(received.isInPerson == false)
    }

    @Test("A link in text, with spaces around it, is received as a scanned code, in person")
    func openText() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        try await invites.receive("  \(url.absoluteString)\n", inPerson: true)
        #expect(invites.received?.person.id == Cast.dev.id)
        #expect(invites.received?.isInPerson == true)
    }

    @Test("An invite with a contact's name and other keys carries a notice")
    func openLookalike() async throws {
        try await world.addContact(Cast.ada, name: "Anya Lal")
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.eve, name: "Anya Lal"))
        #expect(invites.received?.person.notice?.reason == .looksLikeContact)
        #expect(invites.received?.person.notice?.contactID == Cast.ada.id)
    }

    @Test("A contact's invite is received as theirs, by the name their contact shows")
    func openContact() async throws {
        try await world.addContact(Cast.ada, name: "Ada", nickname: "Aunt Ada")
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.ada, name: "Ada"))
        #expect(invites.received?.person.relationship == .contact)
        #expect(invites.received?.person.name == "Aunt Ada")
        #expect(invites.received?.person.notice == nil)
    }

    @Test("An invite from someone asked, or asking, is received as that request")
    func openRequests() async throws {
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.dev, name: "Dev"))
        #expect(invites.received?.person.relationship == .requestSent)
        try await invites.receive(world.link(from: Cast.cleo, name: "Cleo"))
        #expect(invites.received?.person.relationship == .requestReceived)
    }

    @Test("The person's own invite is refused")
    func openOwn() async throws {
        let invites = world.invites()
        let link = try invites.makeLink()
        await #expect(throws: ContactsUIError.ownIdentity) { try await invites.receive(link.url) }
        #expect(invites.received == nil)
    }

    @Test("What isn't an invite link is refused", arguments: [
        "", "hello", "https://example.com/other#AQID", "https://example.org/invite#AQID", "mailto:someone"
    ])
    func openNotInvite(_ text: String) async {
        let invites = world.invites()
        await #expect(throws: ContactsUIError.notAnInvite) { try await invites.receive(text) }
        #expect(invites.received == nil)
    }

    @Test("Text longer than any invite link is refused before it's read")
    func openTooLong() async {
        let invites = world.invites()
        let text = "https://example.com/invite#" + String(repeating: "A", count: InviteModel.maximumTextLength)
        await #expect(throws: ContactsUIError.notAnInvite) { try await invites.receive(text) }
    }

    @Test("A damaged invite is refused")
    func openDamaged() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        var text = url.absoluteString
        let index = text.index(text.endIndex, offsetBy: -10)
        let replaced = text[index] == "A" ? "B" : "A"
        text.replaceSubrange(index...index, with: replaced)
        await #expect(throws: ContactsUIError.malformedInvite) { try await invites.receive(text) }
    }

    @Test("An expired invite is refused")
    func openExpired() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev", lifetime: 60)
        world.clock.advance(by: .seconds(60))
        await #expect(throws: ContactsUIError.inviteExpired) { try await invites.receive(url) }
    }

    @Test("A store that can't be read refuses to take the invite")
    func openUnreadable() async throws {
        let invites = world.invites()
        world.files.fail([.load], with: TestFailure())
        await #expect(throws: ContactsUIError.storageFailed) {
            try await invites.receive(world.link(from: Cast.dev, name: "Dev"))
        }
    }

    @Test("Putting the invite away leaves none received")
    func dismiss() async throws {
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.dev, name: "Dev"))
        invites.dismissReceived()
        #expect(invites.received == nil)
        invites.dismissReceived()
    }

    // MARK: Asking

    @Test("Asking hands over a request with their invite, and shows it sent")
    func sendRequest() async throws {
        let dev = world.otherStore(of: Cast.dev, name: "Dev")
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        try await invites.receive(url)

        try await invites.sendRequest()

        #expect(invites.received?.person.relationship == .requestSent)
        let message = try #require(world.delivery.messages.first)
        #expect(message.recipient == Cast.dev.publicIdentity)
        guard case .requestReceived(let request) = try await dev.receive(message.data) else {
            Issue.record("The request didn't reach Dev")
            return
        }
        #expect(request.id == Cast.person.id)
        #expect(request.invite?.publicIdentity == Cast.dev.publicIdentity)
    }

    @Test("Asking from a code scanned in person makes a verified contact once they accept")
    func sendRequestInPerson() async throws {
        let dev = world.otherStore(of: Cast.dev, name: "Dev")
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        try await invites.receive(url.absoluteString, inPerson: true)
        try await invites.sendRequest()

        _ = try await dev.receive(try #require(world.delivery.messages.first).data)
        let reply = try await dev.acceptRequest(from: Cast.person.id).reply
        guard case .contactAdded(let contact, _) = try await world.store.receive(reply.data) else {
            Issue.record("Dev's acceptance didn't make them a contact")
            return
        }
        #expect(contact.isVerified)
    }

    @Test("Asking someone who asked already accepts them instead")
    func sendRequestToAsker() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.cleo, name: "Cleo"))
        try await invites.sendRequest()
        #expect(invites.received?.person.relationship == .contact)
        #expect(world.delivery.messages.count == 1)
    }

    @Test("A contact's code scanned in person marks them verified, and asks nothing")
    func verifyContactInPerson() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let invites = world.invites()
        let url = try world.link(from: Cast.ada, name: "Ada")
        try await invites.receive(url.absoluteString, inPerson: true)

        try await invites.sendRequest()

        #expect(try await world.store.load(Cast.ada.id)?.isVerified == true)
        #expect(invites.received?.person.verifications.map(\.id) == ["safety-number"])
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("A contact's link opened from afar asks nothing and verifies nothing")
    func contactFromAfar() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.ada, name: "Ada"))

        try await invites.sendRequest()

        #expect(try await world.store.load(Cast.ada.id)?.isVerified == false)
        #expect(try await world.store.snapshot().requests.isEmpty)
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("Asking with nothing received is refused")
    func sendRequestWithoutInvite() async {
        let invites = world.invites()
        await #expect(throws: ContactsUIError.notFound) { try await invites.sendRequest() }
    }

    @Test("Asking someone blocked is refused, and nothing is handed over")
    func sendRequestBlocked() async throws {
        try await world.store.block(Cast.dev.id)
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.dev, name: "Dev"))
        #expect(invites.received?.person.isBlocked == true)
        await #expect(throws: ContactsUIError.blocked) { try await invites.sendRequest() }
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("A request that can't be handed over is saved all the same")
    func sendRequestUndelivered() async throws {
        let invites = world.invites()
        try await invites.receive(world.link(from: Cast.dev, name: "Dev"))
        world.delivery.fail()
        await #expect(throws: ContactsUIError.deliveryFailed) { try await invites.sendRequest() }
        #expect(invites.received?.person.relationship == .requestSent)
    }

    @Test("A contact's code scanned in person and expired since verifies nothing, and says why")
    func verifyContactExpired() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let invites = world.invites()
        let url = try world.link(from: Cast.ada, name: "Ada", lifetime: 300)
        try await invites.receive(url.absoluteString, inPerson: true)
        world.clock.advance(by: .seconds(300))

        await #expect(throws: ContactsUIError.inviteExpired) { try await invites.sendRequest() }

        #expect(try await world.store.load(Cast.ada.id)?.isVerified == false)
        #expect(world.delivery.messages.isEmpty)
    }
}
