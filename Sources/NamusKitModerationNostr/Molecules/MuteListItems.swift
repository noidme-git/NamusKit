import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

/// How a block list and a person's mute list (NIP-51, kind 10000) name the same things: people by their keys,
/// through the app's ``PersonKeys``, words as `word` tags, topics as `t` tags and notes by their event IDs as `e`
/// tags. A person the app knows no key for, and a subject that isn't an event, have no mute list item and stay on the
/// device; an address, and a tag the kit doesn't know, name no block list item and stay in the mute list as they are.
struct MuteListItems: Sendable {
    /// The keys of the app's people.
    let keys: PersonKeys
    /// Where a new item goes in the list.
    let privacy: NostrBlockListStore.Privacy

    /// The mute list's item for `item`; nil for one that stays on the device.
    func listItem(for item: BlockList.Item) -> ListEvent.Item? {
        switch item {
        case .person(let person): keys.key(for: person).map(ListEvent.Item.person)
        case .word(let word): word.isEmpty ? nil : .word(word)
        case .topic(let topic): topic.isEmpty ? nil : .topic(topic)
        case .subject(let subject): (try? Event.ID(hexEncoded: subject.rawValue)).map(ListEvent.Item.event)
        }
    }

    /// The block list item a mute list's `item` names; nil for one the block list doesn't name.
    func blockItem(for item: ListEvent.Item) -> BlockList.Item? {
        switch item {
        case .person(let key): keys.person(for: key).map(BlockList.Item.person)
        case .event(let id): ContentID(rawValue: id.hexEncodedString()).map(BlockList.Item.subject)
        case .topic(let topic): .topic(topic)
        case .word(let word): .word(word)
        case .address, .other: nil
        }
    }

    /// The block list items among `items`.
    func named(_ items: [ListEvent.Item]) -> [BlockList.Item] {
        items.compactMap(blockItem(for:))
    }

    /// A version of the list as a change to the block list: the items `items` name, dated as `base` dates them, or
    /// `date`; and the items of `base` the version no longer names, removed at `date`.
    ///
    /// - Parameter base: The relays' copy last seen; nil when there's none, or when the version holds items the kit
    ///   can't open, which may be any of them, so nothing is taken as removed.
    func change(of items: [ListEvent.Item], at date: Date, since base: BlockList.Snapshot?) -> BlockList.Snapshot {
        var blocked: [BlockList.Item: Date] = [:]
        for item in named(items) {
            blocked[item] = base?.items[item] ?? date
        }
        var removals: [BlockList.Item: Date] = [:]
        for (item, _) in base?.items ?? [:] where blocked[item] == nil {
            removals[item] = date
        }
        return BlockList.Snapshot(items: blocked, removals: removals, updatedDate: date)
    }

    /// The list `current` with the items of `snapshot` that a mute list names written in, as it's sealed (which may
    /// still hold unreadable items, for the caller to discard) and as it reads; nil when that changes nothing.
    ///
    /// Items the block list names that `snapshot` doesn't block leave the list; everything else stays where it is; and
    /// items it blocks that the list doesn't hold go where the privacy says, the earliest blocked first.
    ///
    /// - Parameters:
    ///   - current: The newest list on the relays; nil when they hold none.
    ///   - isReadable: Whether the kit read every item of `current`.
    func written(
        _ snapshot: BlockList.Snapshot,
        into current: ListEvent?,
        isReadable: Bool
    ) -> (sealed: ListEvent, published: ListEvent)? {
        let wanted = snapshot.items
            .compactMap { item, date in listItem(for: item).map { (item: $0, date: date, tag: $0.tag.fields) } }
            .sorted { ($0.date, $0.tag.description) < ($1.date, $1.tag.description) }
            .map(\.item)
        let wantedSet = Set(wanted)
        var list = current ?? ListEvent(kind: .muteList)
        let isUnwanted = { (item: ListEvent.Item) in blockItem(for: item) != nil && !wantedSet.contains(item) }
        list.publicItems.removeAll(where: isUnwanted)
        list.privateItems.removeAll(where: isUnwanted)
        let present = Set(list.publicItems + list.privateItems)
        let added = wanted.filter { !present.contains($0) }
        switch privacy {
        case .private: list.privateItems += added
        case .public: list.publicItems += added
        }
        let published = ListEvent(
            kind: .muteList, identifier: list.identifier, publicItems: list.publicItems, privateItems: list.privateItems
        )
        if isReadable, current == published || (current == nil && wanted.isEmpty) {
            return nil
        }
        return (list, published)
    }

    /// The public items in the tags of `event`, a version of the list that didn't open: every tag but its `d` tag.
    static func items(inTagsOf event: Event) -> [ListEvent.Item] {
        event.tags.filter { $0.name != "d" }.map(ListEvent.Item.init)
    }
}
