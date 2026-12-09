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
        await waitUntil { invites.link == .expired(link) }
        #expect(invites.link.timeRemaining(at: world.clock.date) == .zero)
    }

    @Test("A new profile goes into the links made after it")
    func profileChange() throws {
        let invites = world.invites()
        invites.profile = Profile(name: "Me, again")
        #expect(try invites.makeLink().invite.profile.name == "Me, again")
    }

    // MARK: Opening someone's invite

    @Test("Someone's invite opens as a stranger's, by the name they gave")
    func openStranger() async throws {
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.dev, name: "Dev"))

        let opened = try #require(invites.opened)
        #expect(opened.person.id == Cast.dev.id)
        #expect(opened.person.name == "Dev")
        #expect(opened.person.relationship == .stranger)
        #expect(opened.person.notice == nil)
        #expect(opened.isInPerson == false)
    }

    @Test("A link in text, with spaces around it, opens as a scanned code, in person")
    func openText() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        try await invites.open("  \(url.absoluteString)\n", inPerson: true)
        #expect(invites.opened?.person.id == Cast.dev.id)
        #expect(invites.opened?.isInPerson == true)
    }

    @Test("An invite with a contact's name and other keys carries a notice")
    func openLookalike() async throws {
        try await world.addContact(Cast.ada, name: "Ada Lovelace")
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.eve, name: "Ada Lovelace"))
        #expect(invites.opened?.person.notice?.reason == .looksLikeContact)
        #expect(invites.opened?.person.notice?.contactID == Cast.ada.id)
    }

    @Test("A contact's invite opens as theirs, by the name their contact shows")
    func openContact() async throws {
        try await world.addContact(Cast.ada, name: "Ada", nickname: "Aunt Ada")
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.ada, name: "Ada"))
        #expect(invites.opened?.person.relationship == .contact)
        #expect(invites.opened?.person.name == "Aunt Ada")
        #expect(invites.opened?.person.notice == nil)
    }

    @Test("An invite from someone asked, or asking, opens as that request")
    func openRequests() async throws {
        try await world.sendRequest(to: Cast.dev, name: "Dev")
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.dev, name: "Dev"))
        #expect(invites.opened?.person.relationship == .requestSent)
        try await invites.open(world.link(from: Cast.cleo, name: "Cleo"))
        #expect(invites.opened?.person.relationship == .requestReceived)
    }

    @Test("The person's own invite is refused")
    func openOwn() async throws {
        let invites = world.invites()
        let link = try invites.makeLink()
        await #expect(throws: PeopleError.ownIdentity) { try await invites.open(link.url) }
        #expect(invites.opened == nil)
    }

    @Test("What isn't an invite link is refused", arguments: [
        "", "hello", "https://example.com/other#AQID", "https://example.org/invite#AQID", "mailto:someone"
    ])
    func openNotInvite(_ text: String) async {
        let invites = world.invites()
        await #expect(throws: PeopleError.notAnInvite) { try await invites.open(text) }
        #expect(invites.opened == nil)
    }

    @Test("Text longer than any invite link is refused before it's read")
    func openTooLong() async {
        let invites = world.invites()
        let text = "https://example.com/invite#" + String(repeating: "A", count: InviteModel.maximumTextLength)
        await #expect(throws: PeopleError.notAnInvite) { try await invites.open(text) }
    }

    @Test("A damaged invite is refused")
    func openDamaged() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        var text = url.absoluteString
        let index = text.index(text.endIndex, offsetBy: -10)
        let replaced = text[index] == "A" ? "B" : "A"
        text.replaceSubrange(index...index, with: replaced)
        await #expect(throws: PeopleError.damagedInvite) { try await invites.open(text) }
    }

    @Test("An expired invite is refused")
    func openExpired() async throws {
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev", lifetime: 60)
        world.clock.advance(by: .seconds(60))
        await #expect(throws: PeopleError.inviteExpired) { try await invites.open(url) }
    }

    @Test("A store that can't be read refuses to open the invite")
    func openUnreadable() async throws {
        let invites = world.invites()
        world.files.fail([.load], with: TestFailure())
        await #expect(throws: PeopleError.storageFailed) {
            try await invites.open(world.link(from: Cast.dev, name: "Dev"))
        }
    }

    @Test("Putting the invite away leaves none open")
    func dismiss() async throws {
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.dev, name: "Dev"))
        invites.dismissOpened()
        #expect(invites.opened == nil)
        invites.dismissOpened()
    }

    // MARK: Asking

    @Test("Asking hands over a request with their invite, and shows it sent")
    func sendRequest() async throws {
        let dev = world.otherStore(of: Cast.dev, name: "Dev")
        let invites = world.invites()
        let url = try world.link(from: Cast.dev, name: "Dev")
        try await invites.open(url)

        try await invites.sendRequest()

        #expect(invites.opened?.person.relationship == .requestSent)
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
        try await invites.open(url.absoluteString, inPerson: true)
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
        try await invites.open(world.link(from: Cast.cleo, name: "Cleo"))
        try await invites.sendRequest()
        #expect(invites.opened?.person.relationship == .contact)
        #expect(world.delivery.messages.count == 1)
    }

    @Test("A contact's code scanned in person marks them verified, and asks nothing")
    func verifyContactInPerson() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let invites = world.invites()
        let url = try world.link(from: Cast.ada, name: "Ada")
        try await invites.open(url.absoluteString, inPerson: true)

        try await invites.sendRequest()

        #expect(try await world.store.load(Cast.ada.id)?.isVerified == true)
        #expect(invites.opened?.person.verification == .safetyNumber)
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("A contact's link opened from afar asks nothing and verifies nothing")
    func contactFromAfar() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.ada, name: "Ada"))

        try await invites.sendRequest()

        #expect(try await world.store.load(Cast.ada.id)?.isVerified == false)
        #expect(try await world.store.snapshot().requests.isEmpty)
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("Asking with no invite open is refused")
    func sendRequestWithoutInvite() async {
        let invites = world.invites()
        await #expect(throws: PeopleError.notFound) { try await invites.sendRequest() }
    }

    @Test("Asking someone blocked is refused, and nothing is handed over")
    func sendRequestBlocked() async throws {
        try await world.store.block(Cast.dev.id)
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.dev, name: "Dev"))
        #expect(invites.opened?.person.isBlocked == true)
        await #expect(throws: PeopleError.blocked) { try await invites.sendRequest() }
        #expect(world.delivery.messages.isEmpty)
    }

    @Test("A request that can't be handed over is saved all the same")
    func sendRequestUndelivered() async throws {
        let invites = world.invites()
        try await invites.open(world.link(from: Cast.dev, name: "Dev"))
        world.delivery.fail()
        await #expect(throws: PeopleError.deliveryFailed) { try await invites.sendRequest() }
        #expect(invites.opened?.person.relationship == .requestSent)
    }
}
