import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitSearch
import Testing
@testable import NamusKitChatsUI

// MARK: - Failures of the service and the search

extension LogCoverageTests {
    @Test func aListThatCantBeReadIsAnError() async throws {
        world.store.fail([.loadSummaries])
        _ = try await started()

        expectEntry(.error, "chats-ui", "Couldn't list the conversations")
        expectNothingPersonal()
    }

    @Test func actionsTheServiceRefusesAreErrors() async throws {
        let service = world.store
        let scene = try await started()
        let inbox = scene.inbox
        let chat = scene.first
        let herd = scene.second
        let chatToken = token(chat.id)

        service.fail([.mute])
        await #expect(throws: InboxError.storageFailed) { try await inbox.mute(chat.id) }
        service.stopFailing()
        service.fail([.setArchived])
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
        world.store.fail([.loadMessages])
        let scene = try await started()

        expectEntry(.warning, "chats-ui", "Couldn't look for replies to the person in \(token(scene.second.id))")
        expectNothingPersonal()
    }

    @Test func aStartAStopOvertakesIsLogged() async throws {
        let service = world.store
        world.direct(with: zebra)
        let inbox = world.inbox()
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
        let scene = try await started(search: search)
        let inbox = scene.inbox
        inbox.searchText = "zebra"
        await world.clock.waitForSleepers(count: 1)
        world.clock.advance(by: .milliseconds(250))
        #expect(await eventually { !inbox.isSearchingMessages })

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
