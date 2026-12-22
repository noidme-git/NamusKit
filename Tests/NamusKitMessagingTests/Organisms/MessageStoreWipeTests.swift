import Foundation
import NamusKitCore
import NamusKitIdentity
import Testing
@testable import NamusKitMessaging

/// What a data wipe leaves of a store's files, and how stores name their wipe steps.
@Suite(.timeLimit(.minutes(1)))
struct MessageStoreWipeTests {
    /// The stores' clock, so whether a message is too old to add never hangs on the day the tests run.
    private let now = TestNow()
    private let ana = Identity().publicIdentity

    @Test func storesInDifferentPlacesAddWipeStepsOfTheirOwn() throws {
        let root = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        var registry = Registry()
        for account in ["one", "two"] {
            let directory = root.appending(path: account)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try MessageStore(location: .file(directory.appending(path: "messages.sqlite"))).register(into: &registry)
        }
        try MessageStore(location: .inMemory).register(into: &registry)
        try MessageStore(location: .inMemory).register(into: &registry)

        #expect(registry.entries(of: DataWipe.Step.self).count == 4)
    }

    @Test func aWipeLeavesNoMessageInTheWriteAheadLog() async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "messages-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appending(path: "messages.sqlite")
        let store = try MessageStore(location: .file(url), now: now.closure)
        let chat = Conversation(with: ana)
        try await store.save(chat)
        try await store.add(storedMessage("Wipe me", in: chat.id, author: ana.fingerprint))

        try await store.removeAll()

        let log = directory.appending(path: "messages.sqlite-wal")
        let attributes = try? FileManager.default.attributesOfItem(atPath: log.path(percentEncoded: false))
        let size = attributes?[.size] as? Int ?? 0
        #expect(size == 0)
        let main = try Data(contentsOf: url)
        #expect(main.range(of: Data("Wipe me".utf8)) == nil)
    }
}
