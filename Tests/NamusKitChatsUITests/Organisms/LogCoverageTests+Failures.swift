import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitGroups
import NamusKitMessaging
import NamusKitSearch
import NamusKitTesting
import Testing
@testable import NamusKitChatsUI

// MARK: - Failures of the stores

extension LogCoverageTests {
    @Test func aListThatCantBeReadIsAnErrorAndContactsOrGroupsThatCantAreWarnings() async throws {
        let service = ScriptedInboxService(store: world.store)
        service.fail([.loadSummaries])
        let lockedContacts = FaultInjectingFileStore()
        lockedContacts.fail(with: CoreError.deviceLocked)
        let lockedGroups = FaultInjectingFileStore()
        lockedGroups.fail(with: CoreError.deviceLocked)
        let contacts = ContactStore(identity: Cast.user, files: lockedContacts)
        let groups = GroupStore(identity: Cast.user, files: lockedGroups, secrets: InMemorySecretStore())
        _ = try await started(service: service, contacts: contacts, groups: groups)

        expectEntry(.error, "chats-ui", "Couldn't list the conversations")
        expectEntry(.warning, "chats-ui", "Couldn't read the contacts, people show by their fingerprints for now")
        expectEntry(.warning, "chats-ui", "Couldn't read the groups, they show by their titles for now")
        expectEntry(.warning, "chats-ui", "Couldn't follow the contacts, trying again with the next change")
        expectEntry(.warning, "chats-ui", "Couldn't follow the groups, trying again with the next change")
        expectNothingPersonal()
    }

    @Test func actionsTheStoreRefusesAreErrors() async throws {
        let service = ScriptedInboxService(store: world.store)
        let scene = try await started(service: service)
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
        let chatToken = token(chat.id)

        service.fail([.loadConversation])
        await #expect(throws: InboxError.storageFailed) { try await inbox.mute(chat.id) }
        service.stopFailing()
        service.fail([.save])
        await #expect(throws: InboxError.storageFailed) { try await inbox.archive(chat.id) }
        service.stopFailing()
        service.fail([.markRead])
        await #expect(throws: InboxError.storageFailed) { try await inbox.markRead(chat.id) }
        await #expect(throws: InboxError.storageFailed) { try await inbox.markAllRead() }
        service.stopFailing()
        service.fail([.removeConversation])
        await #expect(throws: InboxError.storageFailed) { try await inbox.removeConversation(herd.id) }

        expectEntry(.error, "chats-ui", "Couldn't mute \(chatToken): ")
        expectEntry(.error, "chats-ui", "Couldn't archive \(chatToken): ")
        expectEntry(.error, "chats-ui", "Couldn't mark \(chatToken) read: ")
        expectEntry(.error, "chats-ui", "Couldn't remove \(token(herd.id)): ")
        expectEntry(.info, "chats-ui", "Marked 2 conversations read: 0 messages")
        expectNothingPersonal()
    }

    @Test func repliesThatCantBeLookedForAreWarnings() async throws {
        let service = ScriptedInboxService(store: world.store)
        service.fail([.loadMessages])
        let scene = try await started(service: service)
        _ = scene

        expectEntry(.warning, "chats-ui", "Couldn't look for replies to the person in \(token(scene.second.id))")
        expectNothingPersonal()
    }

    @Test func aStartAStopOvertakesIsLogged() async throws {
        let service = ScriptedInboxService(store: world.store)
        try await world.direct(with: zebra)
        let inbox = world.inbox(service: service)
        service.summariesGate.arm()
        let first = Task { await inbox.start() }
        await service.summariesGate.waitForArrival()
        inbox.stop()
        await inbox.start()
        service.summariesGate.open()
        await first.value

        expectEntry(.debug, "chats-ui", "Stopped while starting: following nothing")
        expectNothingPersonal()
    }

    @Test func searchesThatFailAreCancelledOrOvertakenAreLogged() async throws {
        let search = ScriptedMessageSearch(index: world.index, script: .fail(.busy))
        let scene = try await started(service: ScriptedInboxService(store: world.store), search: search)
        let inbox = scene.inbox
        inbox.searchText = "zebra"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await waitUntil { !inbox.isSearchingMessages }

        search.setScript(.stopWhenCancelled)
        inbox.searchText = "zebr"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await search.gate.waitForArrival()
        inbox.searchText = "zeb"
        #expect(await eventually { hasEntry("A search for messages was cancelled") })

        search.setScript(.holdUntilOpened)
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        await search.gate.waitForArrival()
        inbox.searchText = "ze"
        search.gate.open()
        #expect(await eventually { hasEntry("A search for messages was overtaken by what was typed next") })

        expectEntry(.error, "chats-ui.search", "Couldn't search the messages")
        expectEntry(.debug, "chats-ui.search", "A search for messages was cancelled")
        expectEntry(.debug, "chats-ui.search", "A search for messages was overtaken")
        expectNothingPersonal()
    }

    /// Whether an entry's message starts with `prefix`.
    func hasEntry(_ prefix: String) -> Bool {
        world.sink.entries.contains { $0.message.hasPrefix(prefix) }
    }
}
