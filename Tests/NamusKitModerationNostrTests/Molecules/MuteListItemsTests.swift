import Foundation
import NamusKitCore
import NamusKitModeration
@testable import NamusKitModerationNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// How a block list and a mute list name the same things, and how the store writes one into the other.
struct MuteListItemsTests {
    let items = MuteListItems(keys: BlockStoreHarness.keys, privacy: .private)
    let friendKey = Samples.seller.publicKey
    let earlier = Samples.now.addingTimeInterval(-90)

    @Test("Each item a mute list names comes back as the same block list item")
    func eachNamedItemRoundTrips() throws {
        let named: [BlockList.Item] = [
            .person(BlockStoreHarness.friend), .word("spoiler"), .topic("cars"), BlockStoreHarness.noteSubject
        ]

        let listed = try named.map { try #require(items.listItem(for: $0)) }

        #expect(listed == [.person(friendKey), .word("spoiler"), .topic("cars"), .event(BlockStoreHarness.note)])
        #expect(items.named(listed) == named)
    }

    @Test(
        "A person with no key, a subject that isn't an event, and an empty word or topic stay on the device",
        arguments: [
            BlockList.Item.person(BlockStoreHarness.keyless), .subject(.sample("listing-42")), .word(""), .topic("")
        ]
    )
    func unnamedItemsStayOnTheDevice(_ item: BlockList.Item) {
        #expect(items.listItem(for: item) == nil)
    }

    @Test("An address, a stranger's key and a tag the kit doesn't know name no block list item")
    func othersNameNothing() throws {
        let others: [ListEvent.Item] = [
            .address(try #require(Event.Address(tagValue: "30000:\(friendKey.hexEncodedString()):set"))),
            .person(PrivateKey(testSeed: "unknown").publicKey),
            ListEvent.Item(Event.Tag("emoji", ["wave"]))
        ]

        #expect(items.named(others).isEmpty)
    }

    @Test("A version comes in dated as the relays' copy last seen dates its items, and what it dropped is removed")
    func aChangeSinceTheBase() {
        let base = BlockList.Snapshot(items: [.word("spoiler"): earlier, .topic("cars"): earlier], updatedDate: earlier)

        let change = items.change(of: [.word("spoiler"), .person(friendKey)], at: Samples.now, since: base)

        #expect(change.items == [.word("spoiler"): earlier, .person(BlockStoreHarness.friend): Samples.now])
        #expect(change.removals == [.topic("cars"): Samples.now])
        #expect(change.updatedDate == Samples.now)
    }

    @Test("Writing a list changes only its own items, adds new ones privately, earliest first, and keeps the rest")
    func writingKeepsOthers() throws {
        let other = ListEvent.Item(Event.Tag("emoji", ["wave"]))
        let current = ListEvent(kind: .muteList, publicItems: [other, .word("old")], privateItems: [.topic("cars")])
        let snapshot = BlockList.Snapshot(
            items: [.topic("cars"): earlier, .word("later"): Samples.now, .word("sooner"): earlier],
            updatedDate: Samples.now
        )

        let written = try #require(items.written(snapshot, into: current, isReadable: true))

        #expect(written.published.publicItems == [other])
        #expect(written.published.privateItems == [.topic("cars"), .word("sooner"), .word("later")])
        #expect(written.sealed == written.published)
    }

    @Test("Writing what the list holds already, or nothing when there's no list, changes nothing")
    func nothingNew() {
        let current = ListEvent(kind: .muteList, privateItems: [.word("spoiler")])
        let snapshot = BlockList.Snapshot(items: [.word("spoiler"): earlier], updatedDate: earlier)
        let onlyLocal = BlockList.Snapshot(items: [.subject(.sample("listing-42")): earlier], updatedDate: earlier)

        #expect(items.written(snapshot, into: current, isReadable: true) == nil)
        #expect(items.written(onlyLocal, into: nil, isReadable: true) == nil)
    }

    @Test("A list the kit can't read all of is written over even when its readable items match")
    func anUnreadableListIsWritten() throws {
        let current = ListEvent(kind: .muteList, publicItems: [.word("spoiler")])
        let snapshot = BlockList.Snapshot(items: [.word("spoiler"): earlier], updatedDate: earlier)

        let written = try #require(items.written(snapshot, into: current, isReadable: false))

        #expect(written.published.publicItems == [.word("spoiler")])
    }

    @Test("A public store adds new items to the event's tags")
    func publicItems() throws {
        let items = MuteListItems(keys: BlockStoreHarness.keys, privacy: .public)
        let snapshot = BlockList.Snapshot(items: [.word("spoiler"): earlier], updatedDate: earlier)

        let written = try #require(items.written(snapshot, into: nil, isReadable: true))

        #expect(written.published.publicItems == [.word("spoiler")])
        #expect(written.published.privateItems.isEmpty)
    }
}
