import Foundation
import NamusKitCore
import Testing
@testable import NamusKitModeration

/// How two devices' block lists merge: by the union of their items, where an item goes when it was unblocked after
/// it was blocked, on either device, and removals are kept only for the window the list gives them.
struct BlockListMergeTests {
    typealias Snapshot = BlockList.Snapshot

    static let start = Date(timeIntervalSince1970: 1_767_225_600)
    static let window = Self.start.addingTimeInterval(-30 * 86_400)

    static func at(_ seconds: TimeInterval) -> Date {
        start.addingTimeInterval(seconds)
    }

    static func person(_ text: String) throws -> BlockList.Item {
        .person(try #require(PersonID(rawValue: text)))
    }

    @Test("Two lists merge by the union of their items, and the later date")
    func union() throws {
        let local = Snapshot(items: [try Self.person("a"): Self.at(1)], updatedDate: Self.at(1))
        let remote = Snapshot(items: [.word("spoiler"): Self.at(2)], updatedDate: Self.at(2))
        let merged = local.merging(remote, keepingRemovalsSince: Self.window)
        #expect(merged == Snapshot(
            items: [try Self.person("a"): Self.at(1), .word("spoiler"): Self.at(2)],
            updatedDate: Self.at(2)
        ))
    }

    @Test("An item unblocked here after the other device blocked it stays unblocked")
    func newerRemovalWins() throws {
        let item = try Self.person("a")
        let local = Snapshot(removals: [item: Self.at(3)], updatedDate: Self.at(3))
        let remote = Snapshot(items: [item: Self.at(1)], updatedDate: Self.at(5))
        let merged = local.merging(remote, keepingRemovalsSince: Self.window)
        #expect(merged.items[item] == nil)
        #expect(merged.removals == [item: Self.at(3)])
        #expect(merged.updatedDate == Self.at(5))
    }

    @Test("An item the other device blocked after it was unblocked here is blocked again")
    func olderRemovalLoses() throws {
        let item = try Self.person("a")
        let local = Snapshot(removals: [item: Self.at(1)], updatedDate: Self.at(1))
        let remote = Snapshot(items: [item: Self.at(3)], updatedDate: Self.at(3))
        let merged = local.merging(remote, keepingRemovalsSince: Self.window)
        #expect(merged == Snapshot(items: [item: Self.at(3)], updatedDate: Self.at(3)))
    }

    @Test("The other device's removals unblock what this one blocked before them")
    func remoteRemovalApplies() throws {
        let item = BlockList.Item.topic("football")
        let local = Snapshot(items: [item: Self.at(1)], updatedDate: Self.at(1))
        let remote = Snapshot(removals: [item: Self.at(2)], updatedDate: Self.at(2))
        #expect(local.merging(remote, keepingRemovalsSince: Self.window).items[item] == nil)
        #expect(remote.merging(local, keepingRemovalsSince: Self.window).items[item] == nil)
    }

    @Test("A block and an unblock at the same moment leave the item blocked")
    func tieKeepsTheBlock() throws {
        let item = try Self.person("a")
        let local = Snapshot(items: [item: Self.at(1)], updatedDate: Self.at(1))
        let remote = Snapshot(removals: [item: Self.at(1)], updatedDate: Self.at(1))
        #expect(local.merging(remote, keepingRemovalsSince: Self.window).items[item] == Self.at(1))
    }

    @Test("Removals are kept 30 days, and pruned once older")
    func pruning() throws {
        let kept = try Self.person("kept")
        let pruned = try Self.person("pruned")
        let local = Snapshot(
            removals: [kept: Self.window, pruned: Self.window.addingTimeInterval(-1)],
            updatedDate: Self.window
        )
        let merged = local.merging(.empty, keepingRemovalsSince: Self.window)
        #expect(merged.removals == [kept: Self.window])
    }

    @Test("A removal pruned in a merge still unblocks the older block that merge brings")
    func prunedRemovalAppliesOnce() throws {
        let item = try Self.person("a")
        let removal = Self.window.addingTimeInterval(-1)
        let local = Snapshot(removals: [item: removal], updatedDate: removal)
        let restored = Snapshot(items: [item: removal.addingTimeInterval(-60)], updatedDate: removal)
        let merged = local.merging(restored, keepingRemovalsSince: Self.window)
        #expect(merged.items.isEmpty)
        #expect(merged.removals.isEmpty)
    }
}
