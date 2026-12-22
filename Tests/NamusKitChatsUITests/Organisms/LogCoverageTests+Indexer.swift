import Foundation
import NamusKitCore
import NamusKitMessaging
import NamusKitSearch
import NamusKitTesting
import Testing
@testable import NamusKitChatsUI

// MARK: - The indexer

extension LogCoverageTests {
    @Test func theIndexerLogsWhatItIndexes() async throws {
        let scene = try await started()
        let chat = scene.first
        let herd = scene.second
        let indexer = MessageIndexer(store: world.store, index: world.index, log: world.log)
        await indexer.start()
        await indexer.start()
        try await indexer.rebuild()
        let message = Sample.incoming("zebra", in: chat.id, from: zebra, at: 9)
        await indexer.apply(.messagesSaved([message], in: chat.id))
        await indexer.apply(.messagesRemoved([message.id], from: chat.id))
        await indexer.apply(.conversationRemoved(herd.id))
        await indexer.apply(.allRemoved)
        await indexer.stop()
        await indexer.stop()

        expectEntry(.info, "chats-ui.indexer", "Started indexing messages as they change")
        expectEntry(.debug, "chats-ui.indexer", "Following the store already")
        expectEntry(.info, "chats-ui.indexer", "Rebuilt the index: 2 messages in 2 conversations")
        expectEntry(.debug, "chats-ui.indexer", "Indexed 1 messages of \(token(chat.id))")
        expectEntry(.debug, "chats-ui.indexer", "Took 1 removed messages of \(token(chat.id)) out of the index")
        expectEntry(.debug, "chats-ui.indexer", "Took the messages of removed conversation \(token(herd.id))")
        expectEntry(.info, "chats-ui.indexer", "Took every message out of the index")
        expectEntry(.info, "chats-ui.indexer", "Stopped indexing messages")
        expectEntry(.debug, "chats-ui.indexer", "Not following the store")
        expectNothingPersonal()
    }

    @Test func theIndexerLogsChangesHeldWhileARebuildSavesAPage() async throws {
        let scene = try await started()
        let chat = scene.first
        let history = ScriptedMessageHistory(store: world.store)
        let indexer = MessageIndexer(history: history, index: world.index, log: world.log)
        history.pageGate.arm()
        let rebuild = Task { try await indexer.rebuild() }
        await history.pageGate.waitForArrival()
        await indexer.apply(.messagesSaved([Sample.incoming("zebra", in: chat.id, from: zebra, at: 9)], in: chat.id))
        history.pageGate.open()
        try await rebuild.value

        expectEntry(.debug, "chats-ui.indexer", "Held a change while a rebuild saves a page read before it")
        expectEntry(.debug, "chats-ui.indexer", "Brought in 1 changes held while a rebuild saved a page read before")
        expectNothingPersonal()
    }

    @Test func anIndexThatFailsIsLoggedAsAnError() async throws {
        let scene = try await started()
        let chat = scene.first
        // A file where the index's directory should be: the index can't be made there.
        let notADirectory = FileManager.default.temporaryDirectory.appending(path: "chats-ui-\(UUID().uuidString)")
        try Data().write(to: notADirectory)
        defer { try? FileManager.default.removeItem(at: notADirectory) }
        let index = SearchIndex(storage: .file(path: "index.sqlite", files: DiskFileStore(directory: notADirectory)))
        let indexer = MessageIndexer(store: world.store, index: index, log: world.log)

        await #expect(throws: (any Error).self) { try await indexer.rebuild() }
        await indexer.apply(.messagesSaved([Sample.incoming("zebra", in: chat.id, from: zebra, at: 9)], in: chat.id))

        expectEntry(.error, "chats-ui.indexer", "Couldn't rebuild the index after 0 messages")
        expectEntry(.error, "chats-ui.indexer", "Couldn't bring a change to the index")
        expectNothingPersonal()
    }
}
