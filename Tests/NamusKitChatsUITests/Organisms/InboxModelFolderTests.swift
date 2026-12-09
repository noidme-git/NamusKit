import Foundation
import NamusKitChatsUI
import NamusKitIdentity
import NamusKitMessaging
import Testing

/// The person's folders: made, renamed, filled, emptied and removed.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct InboxModelFolderTests {
    let world: World

    init() throws {
        world = try World()
    }

    @Test func aFolderIsMadeWithItsNameCleanedAndEachConversationOnce() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()

        let folder = try await inbox.createFolder(named: "  Close \n friends ", with: [ana.id, ben.id, ana.id])
        #expect(folder.name == "Close friends")
        #expect(folder.conversations == [ana.id, ben.id])
        #expect(inbox.folders == [folder])

        inbox.filter = .folder(folder.id)
        #expect(Set(inbox.rows.map(\.id)) == [ana.id, ben.id])
    }

    @Test func aFolderNeedsAName() async throws {
        let inbox = world.inbox()
        await inbox.start()
        await #expect(throws: InboxError.invalidFolderName) {
            try await inbox.createFolder(named: " \n ")
        }
        let folder = try await inbox.createFolder(named: "Work")
        await #expect(throws: InboxError.invalidFolderName) {
            try await inbox.renameFolder(folder.id, to: "")
        }
        #expect(inbox.folders.first?.name == "Work")
    }

    @Test func aFolderIsRenamedFilledAndEmptied() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let cleo = try await world.direct(with: Cast.cleo)
        let inbox = world.inbox()
        await inbox.start()
        let folder = try await inbox.createFolder(named: "Work", with: [ana.id])

        try await inbox.renameFolder(folder.id, to: "Office")
        try await inbox.addConversations([cleo.id, ana.id, ben.id], to: folder.id)
        #expect(inbox.folders.first?.name == "Office")
        #expect(inbox.folders.first?.conversations == [ana.id, cleo.id, ben.id])

        try await inbox.removeConversations([ana.id, .group("never")], from: folder.id)
        #expect(inbox.folders.first?.conversations == [cleo.id, ben.id])
    }

    @Test func aFolderThatsGoneIsReported() async throws {
        let inbox = world.inbox()
        await inbox.start()
        let missing = UUID()
        await #expect(throws: InboxError.folderNotFound) {
            try await inbox.renameFolder(missing, to: "Name")
        }
        await #expect(throws: InboxError.folderNotFound) {
            try await inbox.removeFolder(missing)
        }
        await #expect(throws: InboxError.folderNotFound) {
            try await inbox.addConversations([], to: missing)
        }
        await #expect(throws: InboxError.folderNotFound) {
            try await inbox.removeConversations([], from: missing)
        }
    }

    @Test func removingAFolderLeavesItsConversations() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        let folder = try await inbox.createFolder(named: "Family", with: [ana.id])
        try await inbox.removeFolder(folder.id)
        #expect(inbox.folders.isEmpty)
        #expect(inbox.rows.map(\.id) == [ana.id])
        #expect(try await world.store.loadConversation(ana.id) != nil)
    }

    @Test func aFolderShowsOnlyConversationsOfTheMainList() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let inbox = world.inbox()
        await inbox.start()
        let folder = try await inbox.createFolder(named: "Family", with: [ana.id, ben.id])
        try await inbox.archive(ben.id)
        inbox.filter = .folder(folder.id)
        #expect(inbox.rows.map(\.id) == [ana.id])
    }
}
