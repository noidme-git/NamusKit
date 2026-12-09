import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitTesting
import Testing
@testable import NamusKitContactsUI

/// Every operation of this kit that reads or writes a store, changes what's shown, decides, or fails writes to the log
/// it's given: at the level docs/KITS.md sets, under the kit's categories, and never with a name, a nickname, a
/// search, a link, a safety number or a fingerprint in the clear.
///
/// The tests call people "Zebra", search for "zebra", and check that no entry holds that word, a fingerprint, a link
/// or a safety number. They drive the models over in-memory stores, so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world = World()

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = world.sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects that no entry holds a name, a search, a fingerprint, a link or a safety number in the clear.
    func expectNothingPersonal(
        links: [URL] = [],
        safetyNumbers: [SafetyNumber] = [],
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let people = [Cast.person, Cast.ada, Cast.bob, Cast.cleo, Cast.dev, Cast.eve]
        var secrets = people.flatMap { [$0.id.hexEncodedString(), $0.id.formatted(.short), $0.id.formatted(.full)] }
        secrets += links.flatMap { [$0.absoluteString, $0.fragment ?? $0.absoluteString] }
        secrets += safetyNumbers.flatMap { [$0.digits, $0.formatted()] }
        for entry in world.sink.entries {
            #expect(
                entry.message.localizedCaseInsensitiveContains("zebra") == false,
                "\(entry.category): \(entry.message)",
                sourceLocation: sourceLocation
            )
            for secret in secrets {
                #expect(
                    entry.message.localizedCaseInsensitiveContains(secret) == false,
                    "\(entry.category): \(entry.message)",
                    sourceLocation: sourceLocation
                )
            }
        }
    }

    /// The token an identifier is written as.
    func token(_ id: Fingerprint) -> String {
        world.redactor.redact(id)
    }

    // MARK: The contact list

    @Test("The list logs appearing, following, searching, its policy, presence and going away")
    func listScreen() async throws {
        try await world.addContact(Cast.ada, name: "Zebra Stripe", nickname: "Zebra Mum")
        let list = world.list()
        await list.start()
        list.searchText = "zebra"
        list.searchText = ""
        list.policy.grouping = .ungrouped
        list.setPresence(.online, for: Cast.ada.id)
        list.stop()

        expectEntry(.notice, "contacts-ui.list", "The contact list appeared")
        expectEntry(.debug, "contacts-ui.list", "Following the contacts: 1 contact(s)")
        expectEntry(.debug, "contacts-ui.list", "Showing 1 of 1 contact(s)")
        expectEntry(.info, "contacts-ui.list", "Searching the contacts: true")
        expectEntry(.info, "contacts-ui.list", "Searching the contacts: false")
        expectEntry(.notice, "contacts-ui.list", "grouped by ungrouped")
        expectEntry(.debug, "contacts-ui.list", "\(token(Cast.ada.id)) shows as online")
        expectEntry(.debug, "contacts-ui.list", "Stopped following the contacts")
        expectEntry(.notice, "contacts-ui.list", "The contact list went away")
        expectNothingPersonal()
    }

    @Test("The list logs each action at info, a refusal at warning, and a failure at error")
    func listActions() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        try await world.receiveRequest(from: Cast.dev, name: "Zebra Two")
        try await world.sendRequest(to: Cast.eve, name: "Zebra Three")
        let list = world.list()
        await list.start()

        try await list.accept(Cast.cleo.id)
        try await list.decline(Cast.dev.id)
        try await list.resendRequest(to: Cast.eve.id)
        try await list.cancelRequest(to: Cast.eve.id)
        try await list.block(Cast.bob.id)
        try await list.unblock(Cast.bob.id)
        try await list.remove(Cast.cleo.id)
        _ = try? await list.accept(Cast.ada.id)
        _ = try? await list.resendRequest(to: Cast.ada.id)
        world.files.fail([.save], with: TestFailure())
        _ = try? await list.block(Cast.ada.id)
        world.files.stopFailing()
        try await world.receiveRequest(from: Cast.ada, name: "Zebra Four")
        world.delivery.fail()
        _ = try? await list.accept(Cast.ada.id)

        let category = "contacts-ui.list"
        expectEntry(.info, category, "Accepted the request from \(token(Cast.cleo.id))")
        expectEntry(.info, category, "Declined the request from \(token(Cast.dev.id))")
        expectEntry(.info, category, "Asked \(token(Cast.eve.id)) again")
        expectEntry(.info, category, "Took back the request to \(token(Cast.eve.id))")
        expectEntry(.info, category, "Blocked \(token(Cast.bob.id))")
        expectEntry(.info, category, "Unblocked \(token(Cast.bob.id))")
        expectEntry(.info, category, "Removed the contact \(token(Cast.cleo.id))")
        expectEntry(.debug, category, "Handed over the message to \(token(Cast.cleo.id)) for delivery")
        let ada = token(Cast.ada.id)
        expectEntry(.warning, category, "Couldn't accept the request from \(ada): ContactsError.notFound")
        expectEntry(.warning, category, "Couldn't ask again \(token(Cast.ada.id)): no request waits")
        expectEntry(.error, category, "Couldn't block \(token(Cast.ada.id)): TestFailure")
        expectEntry(.error, category, "Couldn't hand over the message to \(token(Cast.ada.id)) for delivery")
        expectNothingPersonal()
    }

    @Test("The list logs waiting for a request to expire, and reading the store when it has")
    func listExpiry() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(60)))
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let list = world.list()
        await list.start()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(61))
        await waitUntil { list.receivedRequests.isEmpty }

        let entries = world.sink.entries.filter { $0.category == "contacts-ui.list" }
        #expect(entries.contains { $0.level == .debug && $0.message.hasPrefix("Waiting 61.0 seconds") })
        #expect(entries.contains { $0.level == .debug && $0.message.contains("A request's time is up") })
    }

    @Test("A list whose store can't be read logs the failure")
    func listLoadFailure() async {
        world.files.fail([.load], with: TestFailure())
        await world.list().start()
        expectEntry(.error, "contacts-ui.list", "Couldn't read the contacts: TestFailure")
    }

    // MARK: A profile

    @Test("A profile logs appearing, its safety number, each action, and refusals and failures")
    func profile() async throws {
        try await world.addContact(Cast.ada, name: "Zebra Stripe")
        let profile = world.profile(of: Cast.ada)
        await profile.start()
        profile.hasNewKeys = true
        profile.setPresence(.recentlyActive)
        try await profile.markVerified()
        try await profile.markUnverified()
        try await profile.setNickname("Zebra Mum")
        try await profile.mute(for: .seconds(60))
        try await profile.unmute()
        try await profile.mute(for: nil)
        _ = try? profile.share()
        try await profile.markVerified()
        _ = try profile.share()
        try await profile.block()
        try await profile.unblock()
        world.mutes.fail()
        _ = try? await profile.unmute()
        try await profile.remove()
        _ = try? await profile.remove()
        profile.stop()

        let category = "contacts-ui.profile"
        let ada = token(Cast.ada.id)
        expectEntry(.notice, category, "The profile of \(ada) appeared")
        expectEntry(.debug, category, "Worked out the safety number with \(ada)")
        expectEntry(.debug, category, "Read the mute on \(ada): muted: false")
        expectEntry(.notice, category, "\(ada) has new keys: true")
        expectEntry(.debug, category, "\(ada) shows as recently active")
        expectEntry(.info, category, "Marked \(ada) verified")
        expectEntry(.info, category, "Marked \(ada) not verified")
        expectEntry(.info, category, "Changed the nickname of \(ada); it has one: true")
        expectEntry(.info, category, "Muted \(ada) for 60.0 seconds")
        expectEntry(.info, category, "Muted \(ada) until unmuted")
        expectEntry(.info, category, "Unmuted \(ada)")
        expectEntry(.warning, category, "Couldn't share \(ada): their keys aren't verified")
        expectEntry(.info, category, "Shared the contact \(ada), verified: true")
        expectEntry(.info, category, "Blocked \(ada)")
        expectEntry(.info, category, "Unblocked \(ada)")
        expectEntry(.error, category, "Couldn't unmute \(ada): TestFailure")
        expectEntry(.info, category, "Removed the contact \(ada)")
        expectEntry(.warning, category, "Couldn't remove \(ada): not a contact")
        expectEntry(.notice, category, "The profile of \(ada) went away")
        expectNothingPersonal(safetyNumbers: [profile.safetyNumber].compactMap(\.self))
    }

    @Test("A profile logs a mute it can't read, and one that ends")
    func profileMutes() async throws {
        try await world.addContact(Cast.ada, name: "Zebra")
        try await world.mutes.mute(Cast.ada.id, until: testStartDate + 60)
        let profile = world.profile(of: Cast.ada)
        await profile.start()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        await waitUntil { profile.isMuted == false }
        expectEntry(.debug, "contacts-ui.profile", "The mute on \(token(Cast.ada.id)) ended")

        world.mutes.fail()
        let unreadable = world.profile(of: Cast.ada)
        await unreadable.start()
        expectEntry(.error, "contacts-ui.profile", "Couldn't read the mute on \(token(Cast.ada.id)): TestFailure")
        expectNothingPersonal()
    }

    // MARK: Invites

    @Test("Invites log links, opening, asking, refusals, and the code")
    func invites() async throws {
        try await world.addContact(Cast.ada, name: "Zebra")
        let invites = world.invites()
        let link = try invites.makeLink()
        invites.profile = Profile(name: "Zebra Me")
        let theirs = try world.link(from: Cast.dev, name: "Zebra")
        try await invites.open(theirs)
        try await invites.sendRequest()
        invites.dismissOpened()
        _ = try? await invites.open("https://zebra.example/crossing")
        _ = try? await invites.open(link.url)
        _ = try? await invites.sendRequest()

        try await invites.open(world.link(from: Cast.ada, name: "Zebra").absoluteString, inPerson: true)
        try await invites.sendRequest()
        try await invites.open(world.link(from: Cast.ada, name: "Zebra"))
        try await invites.sendRequest()

        await invites.startShowingCode()
        let code = try #require(invites.code.link?.invite)
        try await world.receiveRequest(from: Cast.eve, name: "Zebra", using: code)
        await waitUntil { invites.recentlyAdded != nil }
        invites.stopShowingCode()

        let category = "contacts-ui.invites"
        expectEntry(.info, category, "Made an invite link \(world.redactor.redact(link.id))")
        expectEntry(.notice, category, "Changed what new invites tell people")
        expectEntry(.info, category, "Opened the invite")
        expectEntry(.info, category, "Asked \(token(Cast.dev.id)) with their invite, in person: false")
        expectEntry(.debug, category, "Put away the invite")
        expectEntry(.warning, category, "Couldn't open an invite: ContactsError.notAnInviteLink")
        expectEntry(.warning, category, "it's the person's own")
        expectEntry(.warning, category, "Couldn't ask anyone: no invite is open")
        expectEntry(.info, category, "Marked \(token(Cast.ada.id)) verified, from their code scanned in person")
        expectEntry(.debug, category, "Asked nothing: \(token(Cast.ada.id)) is a contact already")
        expectEntry(.notice, category, "Started showing an invite code")
        expectEntry(.debug, category, "Showing the invite code \(world.redactor.redact(code.id))")
        expectEntry(.info, category, "A request came with the code \(world.redactor.redact(code.id))")
        expectEntry(.info, category, "Added \(token(Cast.eve.id)), who scanned the code")
        expectEntry(.notice, category, "Stopped showing the invite code")
        expectNothingPersonal(links: [link.url, theirs])
    }

    @Test("Invites log a link that expires, and a code that gives way to a new one")
    func inviteExpiry() async throws {
        let invites = world.invites(policy: InvitePolicy(
            linkLifetime: .seconds(60),
            codeLifetime: .seconds(60),
            acceptsRequestsFromShownCode: false
        ))
        let link = try invites.makeLink()
        await invites.startShowingCode()
        let code = try #require(invites.code.link)
        await world.clock.waitForSleepers(count: 2)
        world.clock.advance(by: .seconds(60))
        await waitUntil { invites.link == .expired(link) && invites.code.link != code }

        expectEntry(.debug, "contacts-ui.invites", "The invite link \(world.redactor.redact(link.id)) expired")
        expectEntry(.debug, "contacts-ui.invites", "The invite code \(world.redactor.redact(code.id)) expired")
        expectNothingPersonal(links: [link.url, code.url])
    }
}
