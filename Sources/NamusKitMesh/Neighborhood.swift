import NamusKitIdentity

/// The devices linked to this one, as its open links stand: the identity each link proved it leads to, and the links
/// that haven't proved one yet.
///
/// Links aren't devices. Over Bluetooth two devices are often linked twice, once in each role, so links that proved
/// the same identity lead to one neighbour. A link that hasn't proved an identity counts as a neighbour of its own.
/// Nothing else tells two links to one device from links to two devices, so a device that proves a different
/// identity on each of its links, or none, counts once for each link.
struct Neighborhood: Sendable {
    /// A device linked to this one: the identity it proved, or its link until it proves one.
    enum Neighbor: Sendable, Hashable {
        case identity(Fingerprint)
        case link(Mesh.LinkID)
    }

    /// The identity each link proved it leads to.
    private let identities: [Mesh.LinkID: Fingerprint]
    /// The identities linked directly.
    let peers: Set<Fingerprint>
    /// How many devices are linked: one for each identity linked directly, and one for each link that hasn't proved
    /// an identity.
    let count: Int

    /// The neighbourhood of `links`: each open link, with the identity it proved, or nil when it hasn't proved one.
    init(links: [Mesh.LinkID: Fingerprint?]) {
        identities = links.compactMapValues(\.self)
        peers = Set(identities.values)
        count = peers.count + links.count - identities.count
    }

    /// The device at the other end of `link`. A link that's closed, or hasn't proved an identity, counts on its own.
    func neighbor(over link: Mesh.LinkID) -> Neighbor {
        identities[link].map(Neighbor.identity) ?? .link(link)
    }
}
