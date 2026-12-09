import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitMessaging
import NamusKitTesting
import Testing
@testable import NamusKitChatsUI

/// The person's pins, marks and folders are kept in a file that's never written over before it's read.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct PreferencePersistenceTests {
    let world: World

    init() throws {
        world = try World()
    }

    /// The preferences the file holds now.
    func saved(in files: any FileStore, at path: String = "inbox") throws -> InboxPreferences? {
        try files.load(path).map { try InboxPreferences.decoded(from: $0) }
    }

    @Test func aFileThatCantBeReadIsNeverWrittenOverAndItsPinsComeBackWithTheChangesMadeMeanwhile() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let cleo = try await world.direct(with: Cast.cleo)
        var before = InboxPreferences()
        before.pin(ana.id)
        before.pin(ben.id)
        let files = FaultInjectingFileStore()
        try files.save(before.encoded(), to: "inbox")

        // Locked: the file can't be read, so the pins aren't known yet.
        files.fail([.load], with: CoreError.deviceLocked)
        let inbox = world.inbox(files: files)
        await inbox.start()
        #expect(!inbox.rows.contains { $0.summary.isPinned })
        try await inbox.pin(cleo.id)
        await inbox.unpin(ben.id)
        #expect(inbox.rows.first?.id == cleo.id)
        #expect(files.callCount(of: .save) == 1, "Only the test's own save")

        // Unlocked: the next change reads the file, and makes the changes again on what it holds.
        files.stopFailing()
        try await world.receive("Unlocked", in: ana, from: Cast.ana, at: 5)
        await waitUntil { inbox.rows.filter(\.summary.isPinned).map(\.id) == [cleo.id, ana.id] }
        #expect(try saved(in: files)?.pins == [cleo.id, ana.id])
    }

    @Test func pinsMadeWhileTheFileCantBeReadJoinThoseItHoldsUpToTheLimitTheLatestFirst() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let ben = try await world.direct(with: Cast.ben)
        let cleo = try await world.direct(with: Cast.cleo)
        let dev = try await world.direct(with: Cast.dev)
        var before = InboxPreferences()
        before.pin(ana.id)
        before.pin(ben.id)
        before.pin(cleo.id)
        let files = FaultInjectingFileStore()
        try files.save(before.encoded(), to: "inbox")

        files.fail([.load], with: CoreError.deviceLocked)
        let inbox = world.inbox(files: files)
        await inbox.start()
        try await inbox.pin(dev.id)
        #expect(inbox.rows.filter(\.summary.isPinned).map(\.id) == [dev.id])

        files.stopFailing()
        try await inbox.markUnread(ana.id)
        #expect(inbox.rows.filter(\.summary.isPinned).map(\.id) == [dev.id, cleo.id, ben.id])
        #expect(try saved(in: files)?.pins == [dev.id, cleo.id, ben.id])
    }

    @Test func anActionAfterTheFileCanBeReadSavesEvenWhileAnEarlierReadIsUnderWay() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let files = FaultInjectingFileStore()
        files.fail([.load], with: CoreError.deviceLocked)
        let inbox = world.inbox(files: files)
        await inbox.start()
        // A message makes the inbox read the file again, maybe while the action below asks for it.
        try await world.receive("Locked", in: ana, from: Cast.ana, at: 1)
        files.stopFailing()
        try await inbox.pin(ana.id)
        #expect(try saved(in: files)?.pins == [ana.id])
        try await inbox.markUnread(ana.id)
        #expect(try saved(in: files)?.unreadMarks == [ana.id])
    }

    @Test func aFileANewerVersionWroteIsLeftAsItIs() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let newer = Data([99]) + Data(#"{"future":true}"#.utf8)
        let files = InMemoryFileStore()
        try files.save(newer, to: "inbox")
        let inbox = world.inbox(files: files)
        await inbox.start()
        try await inbox.pin(ana.id)
        #expect(inbox.rows.first?.summary.isPinned == true)
        #expect(try files.load("inbox") == newer)
    }

    @Test func aFileThatHoldsSomethingElseIsReplaced() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let files = InMemoryFileStore()
        try files.save(Data([1]) + Data("garbage".utf8), to: "inbox")
        let inbox = world.inbox(files: files)
        await inbox.start()
        try await inbox.pin(ana.id)
        #expect(try saved(in: files)?.pins == [ana.id])
    }

    @Test func aSaveThatFailsIsMadeAgainWithTheNextChange() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let files = FaultInjectingFileStore()
        let inbox = world.inbox(files: files)
        await inbox.start()
        files.fail([.save], with: CoreError.outOfSpace)
        try await inbox.pin(ana.id)
        #expect(try files.load("inbox") == nil)

        files.stopFailing()
        try await world.receive("Later", in: ana, from: Cast.ana, at: 9)
        await waitUntil { inbox.rows.first?.summary.unreadCount == 1 }
        #expect(try saved(in: files)?.pins == [ana.id])
    }

    @Test func aLaterRevisionIsNeverReplacedByAnEarlierOne() async throws {
        let files = InMemoryFileStore()
        let store = PreferenceStore(files: files, path: "inbox", log: world.log)
        #expect(await store.load() == .loaded(InboxPreferences()))
        var first = InboxPreferences()
        first.pin(.group("first"))
        var second = first
        second.pin(.group("second"))
        #expect(await store.save(second, revision: 2))
        #expect(await store.save(first, revision: 1))
        #expect(try saved(in: files) == second)
    }

    @Test func aSaveMadeBeforeAWipeCantPutBackWhatItRemoved() async throws {
        let files = InMemoryFileStore()
        let store = PreferenceStore(files: files, path: "inbox", log: world.log)
        _ = await store.load()
        var pinned = InboxPreferences()
        pinned.pin(.group("old"))
        try await store.removeAll(through: 3)
        #expect(await store.save(pinned, revision: 3))
        #expect(try files.load("inbox") == nil)
        #expect(await store.save(InboxPreferences(), revision: 4))
        #expect(try saved(in: files) == InboxPreferences())
    }

    @Test func nothingIsSavedBeforeTheFileIsRead() async throws {
        let files = InMemoryFileStore()
        let store = PreferenceStore(files: files, path: "inbox", log: world.log)
        var preferences = InboxPreferences()
        preferences.pin(.group("early"))
        #expect(await !store.save(preferences, revision: 1))
        #expect(try files.load("inbox") == nil)
    }

    @Test func aDataWipeForgetsThePreferencesHereAndInTheFile() async throws {
        let ana = try await world.direct(with: Cast.ana)
        let inbox = world.inbox()
        await inbox.start()
        try await inbox.pin(ana.id)
        try await inbox.createFolder(named: "Family", with: [ana.id])
        inbox.setDraft("Half written", for: ana.id)
        inbox.setPresence(.composing(.text), for: ana.id)
        inbox.selection = ana.id
        inbox.searchText = String(inbox.rows[0].summary.title.prefix(4))
        #expect(!inbox.searchResults.isEmpty)

        var registry = Registry()
        inbox.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = await wipe.run()
        #expect(report.isComplete)
        #expect(try world.files.load("inbox") == nil)
        #expect(inbox.folders.isEmpty)
        #expect(inbox.rows.first?.summary.isPinned == false)
        #expect(inbox.rows.first?.summary.draft == nil)
        #expect(inbox.rows.first?.summary.presence == .hidden)
        #expect(inbox.selection == nil)
        #expect(inbox.searchText.isEmpty)
        #expect(inbox.searchResults.isEmpty)
        #expect(!inbox.isSearchingMessages)

        try await inbox.markUnread(ana.id)
        #expect(try saved(in: world.files)?.pins == [])
        #expect(try saved(in: world.files)?.unreadMarks == [ana.id])
    }
}
