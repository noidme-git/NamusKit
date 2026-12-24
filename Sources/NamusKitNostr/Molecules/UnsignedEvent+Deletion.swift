import Foundation

extension UnsignedEvent {
    /// A request to delete some of `author`'s earlier events (NIP-09, kind 5): by ID, and by address, which takes down
    /// every version at the address up to the request's date.
    ///
    /// It names each event in an `e` tag and each address in an `a` tag, once each and in the order given, and each
    /// kind they're of in a `k` tag, by number: at least one, as relays that check deletions by kind ask, and never a
    /// deletion's, since a deletion that took down a deletion would bring back what that one took down. Relays that
    /// follow NIP-09 stop serving what it names; others keep it, so send it to every relay the events went to.
    ///
    /// ```swift
    /// let deletion = try UnsignedEvent.deletion(
    ///     of: [latest.id], kinds: [latest.kind], addresses: [address], by: key.publicKey, createdAt: .now
    /// ).signed(with: key)
    /// ```
    ///
    /// - Parameters:
    ///   - ids: The events to delete by ID.
    ///   - kinds: The kinds of the events `ids` name, for the `k` tags; the addresses' kinds are added to them, so
    ///     only a deletion by ID alone must give one.
    ///   - addresses: The addresses whose events to delete, each of `author`'s.
    ///   - author: The author of the events, who signs the request.
    ///   - reason: Why, for people to read; empty by default.
    ///   - createdAt: When the request is made: an address's versions up to this date go.
    /// - Throws: ``NostrError/invalidDeletion`` when it names no event and no address, names no kind, has deletions
    ///   among its kinds, or names an address of another author's.
    public static func deletion(
        of ids: [Event.ID] = [],
        kinds: Set<Event.Kind> = [],
        addresses: [Event.Address] = [],
        by author: PublicKey,
        reason: String = "",
        createdAt: Date
    ) throws(NostrError) -> UnsignedEvent {
        let allKinds = kinds.union(addresses.map(\.kind))
        guard !(ids.isEmpty && addresses.isEmpty),
              !allKinds.isEmpty,
              !allKinds.contains(.deletion),
              addresses.allSatisfy({ $0.author == author }) else {
            throw .invalidDeletion
        }
        let tags = ids.uniqued().map { Event.Tag.event($0) }
            + addresses.uniqued().map { Event.Tag.address($0) }
            + allKinds.sorted().map { Event.Tag.kind($0) }
        return UnsignedEvent(author: author, kind: .deletion, tags: tags, content: reason, createdAt: createdAt)
    }
}

extension Event {
    /// What the event asks to delete, when it's a deletion request (NIP-09, kind 5): the events its `e` tags name, by
    /// ID, and the addresses its `a` tags name. Nil for an event of any other kind.
    ///
    /// A deletion takes down only its author's own events. An address names its author, so one of another author's is
    /// left out; an ID doesn't, so take an event down only when its ``author`` is the deletion's. An address's versions
    /// go up to the deletion's ``createdAt``, and a newer version stays. A tag whose value is neither an ID nor an
    /// address is left out.
    public var deletionTargets: (ids: Set<ID>, addresses: Set<Address>)? {
        guard kind == .deletion else { return nil }
        let ids = tags(named: "e").compactMap { tag in tag.value.flatMap { try? ID(hexEncoded: $0) } }
        let addresses = tags(named: "a")
            .compactMap { tag in tag.value.flatMap { Address(tagValue: $0) } }
            .filter { $0.author == author }
        return (Set(ids), Set(addresses))
    }
}

extension Array where Element: Hashable {
    /// The elements, each once, where it first comes.
    fileprivate func uniqued() -> [Element] {
        var seen: Set<Element> = []
        return filter { seen.insert($0).inserted }
    }
}
