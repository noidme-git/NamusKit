import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

extension LogCoverageTests {
    // MARK: Invites

    @Test("Invites log links, receiving, asking, refusals, settings and the code")
    func invites() async throws {
        try await world.addContact(Cast.ada, name: "Zebra")
        let invites = world.invites()
        let link = try invites.makeLink()
        invites.profile = Profile(name: "Zebra Me")
        invites.policy.acceptsRequestsFromShownCode = true
        let theirs = try world.link(from: Cast.dev, name: "Zebra")
        try await invites.receive(theirs)
        try await invites.sendRequest()
        invites.dismissReceived()
        _ = try? await invites.receive("https://zebra.example/crossing")
        _ = try? await invites.receive(link.url)
        _ = try? await invites.sendRequest()

        try await invites.receive(world.link(from: Cast.ada, name: "Zebra").absoluteString, inPerson: true)
        try await invites.sendRequest()
        try await invites.receive(world.link(from: Cast.ada, name: "Zebra"))
        try await invites.sendRequest()
        let card = ContactCard(publicIdentity: Cast.bob.publicIdentity, profile: Profile(name: "Zebra"))
        try await invites.receive(card)
        try await invites.sendRequest()

        await invites.startShowingCode()
        let code = try #require(invites.code.link?.invite)
        try await world.receiveRequest(from: Cast.eve, name: "Zebra Crossing", using: code)
        #expect(await eventually { invites.recentlyAdded != nil })
        let lookalikeCode = try #require(invites.code.link?.invite)
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra", using: lookalikeCode)
        #expect(await eventually { invites.code.link?.id != lookalikeCode.id })
        invites.stopShowingCode()

        let category = "contacts-ui.invites"
        expectEntry(.info, category, "Made an invite link \(world.redactor.redact(link.id))")
        expectEntry(.notice, category, "Changed what new invites tell people")
        expectEntry(.notice, category, "requests with the shown code are accepted at once: true")
        expectEntry(.info, category, "Received the invite")
        expectEntry(.info, category, "Asked \(token(Cast.dev.id)) with their invite, in person: false")
        expectEntry(.debug, category, "Put away what was received from \(token(Cast.dev.id))")
        expectEntry(.warning, category, "Couldn't read an invite: ContactsError.notAnInviteLink")
        expectEntry(.warning, category, "Couldn't take an invite: it's the person's own")
        expectEntry(.warning, category, "Couldn't ask anyone: nothing is received")
        expectEntry(.info, category, "Marked \(token(Cast.ada.id)) verified, from their code scanned in person")
        expectEntry(.debug, category, "Asked nothing: \(token(Cast.ada.id)) is a contact already")
        expectEntry(.info, category, "Received a card of \(token(Cast.bob.id))")
        expectEntry(.info, category, "Asked \(token(Cast.bob.id)) with a card, in person: false")
        expectEntry(.notice, category, "Started showing an invite code")
        expectEntry(.debug, category, "Showing the invite code \(world.redactor.redact(code.id))")
        expectEntry(.info, category, "A request came with the code \(world.redactor.redact(code.id))")
        expectEntry(.info, category, "Added \(token(Cast.eve.id)), who scanned the code")
        expectEntry(.debug, category, "The invite code \(world.redactor.redact(code.id)) is used up: showing a new one")
        let lookalike = world.redactor.redact(lookalikeCode.id)
        expectEntry(.warning, category, "A request with the code \(lookalike) looks like a contact: left waiting")
        expectEntry(.notice, category, "Stopped showing the invite code")
        expectNothingPersonal(links: [link.url, theirs])
    }

    @Test("Invites log a code whose requests must wait, an acceptance not handed over, and an expired code refused")
    func inviteFailures() async throws {
        world.files.fail([.load], with: TestFailure())
        let invites = world.invites(policy: InvitePolicy(acceptsRequestsFromShownCode: true))
        await invites.startShowingCode()
        expectEntry(.warning, "contacts-ui.invites", "Requests with the code will wait for an answer")
        invites.stopShowingCode()

        world.files.stopFailing()
        await invites.startShowingCode()
        world.delivery.fail()
        try await world.receiveRequest(from: Cast.eve, name: "Zebra", using: try #require(invites.code.link?.invite))
        #expect(await eventually { invites.codeError == .deliveryFailed })
        expectEntry(.error, "contacts-ui.invites", "Couldn't hand over the message to \(token(Cast.eve.id))")
        invites.stopShowingCode()

        try await world.addContact(Cast.ada, name: "Zebra")
        let shortLived = try world.link(from: Cast.ada, name: "Zebra", lifetime: 60)
        try await invites.receive(shortLived.absoluteString, inPerson: true)
        world.clock.advance(by: .seconds(60))
        _ = try? await invites.sendRequest()
        expectEntry(.warning, "contacts-ui.invites", "their code scanned in person has expired")
        expectNothingPersonal()
    }

    @Test("Invites log a link that expires, and a code that gives way to a new one")
    func inviteExpiry() async throws {
        let invites = world.invites(policy: InvitePolicy(linkLifetime: .seconds(60), codeLifetime: .seconds(60)))
        let link = try invites.makeLink()
        await invites.startShowingCode()
        let code = try #require(invites.code.link)
        await world.clock.waitForSleepers(count: 2)
        world.clock.advance(by: .seconds(60))
        #expect(await eventually { invites.link == .expired(link) && invites.code.link != code })

        expectEntry(.debug, "contacts-ui.invites", "The invite link \(world.redactor.redact(link.id)) expired")
        expectEntry(.debug, "contacts-ui.invites", "The invite code \(world.redactor.redact(code.id)) expired")
        expectNothingPersonal(links: [link.url, code.url])
    }

    @Test("Every entry no test drives is listed with its reason")
    func undrivenEntries() throws {
        for (fragment, reason) in LogCoverage.undrivenEntries {
            #expect(!reason.isEmpty)
            let sources = try PublicTypes.sourceFiles().map(PublicTypes.sourceText(ofFile:)).joined()
            #expect(sources.contains(fragment), "\(fragment) isn't in the kit's sources any more")
        }
    }
}
