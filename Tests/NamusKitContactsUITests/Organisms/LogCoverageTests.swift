import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitNotifications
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
        expectEntry(.debug, "contacts-ui.list", "Following the block list")
        expectEntry(.debug, "contacts-ui.list", "Showing 1 of 1 contact(s)")
        expectEntry(.info, "contacts-ui.list", "Searching the contacts: true")
        expectEntry(.info, "contacts-ui.list", "Searching the contacts: false")
        expectEntry(.notice, "contacts-ui.list", "grouped by ungrouped")
        expectEntry(.debug, "contacts-ui.list", "\(token(Cast.ada.id)) shows as online")
        expectEntry(.debug, "contacts-ui.list", "Stopped following the contacts")
        expectEntry(.debug, "contacts-ui.list", "Stopped following the block list")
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

        try await list.acceptRequest(from: Cast.cleo.id)
        try await list.declineRequest(from: Cast.dev.id)
        try await list.resendRequest(to: Cast.eve.id)
        try await list.cancelRequest(to: Cast.eve.id)
        try await list.block(Cast.bob.id)
        await list.unblock(Cast.bob.id)
        try await list.remove(Cast.cleo.id)
        _ = try? await list.remove(Cast.cleo.id)
        _ = try? await list.acceptRequest(from: Cast.ada.id)
        _ = try? await list.resendRequest(to: Cast.ada.id)
        _ = try? await list.block(Cast.person.id)
        try await world.receiveRequest(from: Cast.ada, name: "Zebra Four")
        world.delivery.fail()
        _ = try? await list.acceptRequest(from: Cast.ada.id)
        world.files.fail([.save], with: TestFailure())
        _ = try? await list.remove(Cast.ada.id)
        world.files.stopFailing()
        list.reloadPeople()

        let category = "contacts-ui.list"
        expectEntry(.info, category, "Accepted the request from \(token(Cast.cleo.id))")
        expectEntry(.info, category, "Declined the request from \(token(Cast.dev.id))")
        expectEntry(.info, category, "Asked \(token(Cast.eve.id)) again")
        expectEntry(.info, category, "Took back the request to \(token(Cast.eve.id))")
        expectEntry(.info, category, "Blocked \(token(Cast.bob.id))")
        expectEntry(.info, category, "Unblocked \(token(Cast.bob.id))")
        expectEntry(.info, category, "Removed the contact \(token(Cast.cleo.id))")
        expectEntry(.warning, category, "Couldn't remove \(token(Cast.cleo.id)): not a contact")
        expectEntry(.debug, category, "Handed over the message to \(token(Cast.cleo.id)) for delivery")
        let ada = token(Cast.ada.id)
        expectEntry(.warning, category, "Couldn't accept the request from \(ada): ContactsError.notFound")
        expectEntry(.warning, category, "Couldn't ask again \(token(Cast.ada.id)): no request waits")
        expectEntry(.warning, category, "Couldn't block \(token(Cast.person.id)): it's the person's own identity")
        expectEntry(.error, category, "Couldn't hand over the message to \(token(Cast.ada.id)) for delivery")
        expectEntry(.error, category, "Couldn't remove \(token(Cast.ada.id)): TestFailure")
        expectEntry(.debug, category, "Asking the app again about everyone shown")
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
        #expect(await eventually { list.receivedRequests.isEmpty })

        let entries = world.sink.entries.filter { $0.category == "contacts-ui.list" }
        #expect(entries.contains { $0.level == .debug && $0.message.hasPrefix("Waiting 61.0 seconds") })
        #expect(entries.contains { $0.level == .debug && $0.message.contains("A request's time is up") })
    }

    @Test("The list warns when a request outlives its expiration date, as when the store's clock runs behind")
    func listRequestOutlivesExpiry() async throws {
        let world = World(limits: ContactStore.Limits(requestLifetime: .seconds(60)), storeLag: .seconds(2))
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let list = world.list()
        await list.start()
        await world.clock.waitForSleepers(count: 1)
        // Up to the moment the list reads the store again: the store's clock is still short of the expiry then.
        let expiry = try #require(try await world.store.snapshot().nextExpirationDate)
        world.clock.advance(by: Duration.time(until: expiry, from: world.clock.date) + RequestExpiryWait.margin)
        await list.expiry.task?.value

        #expect(list.receivedRequests.map(\.id) == [Cast.cleo.id])
        let warning = world.sink.entries.first { $0.message.hasPrefix("A request outlived") }
        #expect(warning?.category == "contacts-ui.list")
    }

    @Test("A list whose store can't be read logs the failure, at the start and when it reads again")
    func listLoadFailure() async {
        world.files.fail([.load], with: TestFailure())
        let list = world.list()
        await list.start()
        await list.refresh()
        expectEntry(.error, "contacts-ui.list", "Couldn't read the contacts: TestFailure")
        expectEntry(.error, "contacts-ui.list", "Couldn't read the contacts again: TestFailure")
    }

    @Test("A start that a stop overtakes logs that it followed nothing")
    func listStartOvertaken() async throws {
        let gate = GatedFileStore()
        let world = World(base: gate)
        gate.holdNextLoad()
        let list = world.list()
        let starting = Task { await list.start() }
        await gate.waitForHeldLoad()
        list.stop()
        gate.release()
        await starting.value

        let followedNothing = world.sink.entries.contains { entry in
            entry.level == .debug && entry.category == "contacts-ui.list"
                && entry.message == "Didn't follow the contacts: a stop or another start came first"
        }
        #expect(followedNothing)
    }

    // MARK: A profile

    @Test("A profile logs appearing, its safety number, each action, and refusals and failures")
    func profile() async throws {
        try await world.addContact(Cast.ada, name: "Zebra Stripe")
        let profile = world.profile(of: Cast.ada, hasNewKeys: true)
        await profile.start()
        profile.reloadPerson()
        profile.setPresence(.recentlyActive)
        try await profile.markVerified()
        try await profile.markUnverified()
        try await profile.setNickname("Zebra Mum")
        try await profile.mute(for: MuteLength(.seconds(60)))
        try await profile.unmute()
        try await profile.mute(for: MuteLength(.zero))
        try await profile.mute()
        _ = try? profile.share()
        profile.policy.sharesUnverifiedContacts = true
        try await profile.markVerified()
        _ = try profile.share()
        try await profile.block()
        await profile.unblock()
        world.muteFiles.fail([.remove], with: TestFailure())
        _ = try? await profile.unmute()
        try await profile.remove()
        _ = try? await profile.remove()
        profile.stop()

        let category = "contacts-ui.profile"
        let ada = token(Cast.ada.id)
        expectEntry(.notice, category, "The profile of \(ada) appeared")
        expectEntry(.debug, category, "Following the block list")
        expectEntry(.debug, category, "Worked out the safety number with \(ada)")
        expectEntry(.debug, category, "Read the mute on \(ada): muted: false")
        expectEntry(.debug, category, "Showing \(ada) as contact, blocked: false, with a notice: true")
        expectEntry(.debug, category, "Asking the app again about \(ada)")
        expectEntry(.debug, category, "\(ada) shows as recently active")
        expectEntry(.info, category, "Marked \(ada) verified")
        expectEntry(.info, category, "Marked \(ada) not verified")
        expectEntry(.info, category, "Changed the nickname of \(ada); it has one: true")
        expectEntry(.info, category, "Muted \(ada) for 60.0 seconds")
        expectEntry(.info, category, "Unmuted \(ada)")
        expectEntry(.info, category, "Unmuted \(ada) in place of muting them for no time")
        expectEntry(.info, category, "Muted \(ada) until unmuted")
        expectEntry(.warning, category, "Couldn't share \(ada): their keys aren't verified")
        expectEntry(.notice, category, "Sharing unverified contacts: true")
        expectEntry(.info, category, "Shared the contact \(ada), verified: true")
        expectEntry(.info, category, "Blocked \(ada)")
        expectEntry(.info, category, "Unblocked \(ada)")
        expectEntry(.error, category, "Couldn't unmute \(ada): TestFailure")
        expectEntry(.info, category, "Removed the contact \(ada)")
        expectEntry(.warning, category, "Couldn't remove \(ada): not a contact")
        expectEntry(.debug, category, "Stopped following the block list")
        expectEntry(.notice, category, "The profile of \(ada) went away")
        expectNothingPersonal(safetyNumbers: [profile.safetyNumber].compactMap(\.self))
    }

    @Test("A profile logs answering a request under its own category")
    func profileRequests() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Zebra")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()
        try await profile.acceptRequest()
        expectEntry(.info, "contacts-ui.profile", "Accepted the request from \(token(Cast.cleo.id))")
        expectEntry(.debug, "contacts-ui.profile", "Handed over the message to \(token(Cast.cleo.id)) for delivery")
        expectNothingPersonal()
    }

    @Test("A profile logs a mute that ends, and an app with no mutes")
    func profileMutes() async throws {
        try await world.addContact(Cast.ada, name: "Zebra")
        try world.mutes.mute(PersonID(Cast.ada.id), for: MuteLength(.seconds(60)))
        let profile = world.profile(of: Cast.ada)
        await profile.start()
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .seconds(60))
        #expect(await eventually { profile.isMuted == false })
        expectEntry(.debug, "contacts-ui.profile", "The mute on \(token(Cast.ada.id)) ended")

        let unmutable = world.profile(of: Cast.ada, keepsMutes: false)
        await unmutable.start()
        _ = try? await unmutable.mute()
        expectEntry(.debug, "contacts-ui.profile", "Read no mute on \(token(Cast.ada.id)): the app keeps none")
        expectEntry(.warning, "contacts-ui.profile", "Couldn't mute \(token(Cast.ada.id)): the app keeps no mutes")
        expectNothingPersonal()
    }
}
