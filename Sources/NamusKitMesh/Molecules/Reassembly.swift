import Foundation

/// Fragments that have arrived on each link, gathered until their packet is whole.
///
/// It holds at most ``maximumSetsPerLink`` packets per link, each at most `maximumPacketLength` bytes, and drops a
/// packet whose next fragment doesn't come within the timeout. A fragment repeated replaces its earlier copy rather
/// than adding to it, and doesn't count as progress.
struct Reassembly: Sendable {
    private struct Key: Hashable {
        var link: Mesh.LinkID
        var setID: UInt64
    }

    private struct Assembly {
        var count: Int
        var pieces: [Int: Data] = [:]
        var byteCount = 0
        var lastProgress: Duration
    }

    /// How many packets one link may have in pieces at once. A link sends one packet's fragments together, so more
    /// than one or two means fragments were lost.
    static let maximumSetsPerLink = 4

    private var assemblies: [Key: Assembly] = [:]
    let maximumPacketLength: Int
    let timeout: Duration

    init(maximumPacketLength: Int, timeout: Duration) {
        self.maximumPacketLength = maximumPacketLength
        self.timeout = timeout
    }

    /// How many packets are in pieces.
    var count: Int {
        assemblies.count
    }

    /// When the packet waiting longest for its next fragment times out.
    var nextDeadline: Duration? {
        assemblies.values.map { $0.lastProgress + timeout }.min()
    }

    /// Adds a fragment that came over `link`; returns the packet's bytes once the fragment completes it.
    mutating func add(_ fragment: Datagram.Fragment, over link: Mesh.LinkID, at now: Duration) -> Data? {
        let key = Key(link: link, setID: fragment.setID)
        guard fragment.count <= maximumPacketLength else { return nil }
        if let existing = assemblies[key], existing.count != fragment.count {
            // Two packets claim one set: neither can be trusted.
            assemblies[key] = nil
            return nil
        }
        if assemblies[key] == nil {
            makeRoom(on: link)
            assemblies[key] = Assembly(count: fragment.count, lastProgress: now)
        }
        guard var assembly = assemblies[key] else { return nil }
        let replaced = assembly.pieces[fragment.index]
        assembly.byteCount += fragment.piece.count - (replaced?.count ?? 0)
        guard assembly.byteCount <= maximumPacketLength else {
            assemblies[key] = nil
            return nil
        }
        assembly.pieces[fragment.index] = fragment.piece
        if replaced == nil {
            assembly.lastProgress = now
        }
        guard assembly.pieces.count == assembly.count else {
            assemblies[key] = assembly
            return nil
        }
        assemblies[key] = nil
        var packet = Data(capacity: assembly.byteCount)
        for index in 0 ..< assembly.count {
            guard let piece = assembly.pieces[index] else { return nil }
            packet.append(piece)
        }
        return packet
    }

    /// Drops the packets whose next fragment is overdue; returns how many.
    @discardableResult
    mutating func removeExpired(at now: Duration) -> Int {
        let expired = assemblies.filter { $0.value.lastProgress + timeout <= now }.map(\.key)
        for key in expired {
            assemblies[key] = nil
        }
        return expired.count
    }

    /// Drops what came over `link`.
    mutating func removeAll(over link: Mesh.LinkID) {
        assemblies = assemblies.filter { $0.key.link != link }
    }

    mutating func removeAll() {
        assemblies.removeAll()
    }

    /// Drops the stalest packets on `link` until there's room for one more.
    private mutating func makeRoom(on link: Mesh.LinkID) {
        var onLink = assemblies.filter { $0.key.link == link }
        while onLink.count >= Self.maximumSetsPerLink,
              let stalest = onLink.min(by: { $0.value.lastProgress < $1.value.lastProgress })?.key {
            onLink[stalest] = nil
            assemblies[stalest] = nil
        }
    }
}
