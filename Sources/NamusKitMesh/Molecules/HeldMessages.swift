import Foundation

/// The messages waiting for their sender's announce, as when a message overtook it, each until it expires.
///
/// Nothing about a held message has been checked: anyone in range can send messages under a peer ID nobody announced.
/// So it holds at most `capacity`, and once that's passed the room is shared by the link each came over, which a
/// device can't make more of as it can peer IDs: the message that goes is the oldest from the link holding the most,
/// and among links holding as many, the oldest of their messages.
///
/// A link holding no more than an equal share of the room, the capacity divided by the links holding messages, the new
/// message's link included, never loses a message to make room. A flood over one link pushes out another link's
/// messages only while that link holds more, and its own oldest once it holds the most. What it can't stop is a flood
/// over the link a real message came by.
///
/// A copy of a message held already isn't kept twice; one that differs is, so a forged copy can't push out the real
/// one by coming first.
struct HeldMessages: Sendable {
    /// A message waiting for its sender's announce.
    struct Message: Sendable {
        var packet: Packet
        var payload: Data
        /// The link it came over.
        var ingress: Mesh.LinkID
        var expiry: Duration
    }

    /// What came of holding a message.
    enum Outcome: Equatable, Sendable {
        /// It's held.
        case held
        /// It's held, and the oldest message from `link`, which held the most, went to make room.
        case heldInPlaceOfOldest(from: Mesh.LinkID)
        /// The same message is held already, so it isn't held again.
        case copy
    }

    let capacity: Int
    /// The messages held, oldest first.
    private var messages: [Message] = []

    init(capacity: Int) {
        self.capacity = max(1, capacity)
    }

    /// How many messages are held.
    var count: Int {
        messages.count
    }

    /// When the next held message expires, if any is held.
    var nextExpiry: Duration? {
        messages.map(\.expiry).min()
    }

    /// Holds `message`, unless the same message is held already, making room when it's full.
    mutating func hold(_ message: Message) -> Outcome {
        let packet = message.packet
        guard !messages.contains(where: { $0.packet.key == packet.key && $0.packet.body == packet.body }) else {
            return .copy
        }
        messages.append(message)
        guard messages.count > capacity else { return .held }
        let fullest = removeOldestFromTheFullestLink()
        return .heldInPlaceOfOldest(from: fullest)
    }

    /// Takes out the messages held from `sender`, oldest first.
    mutating func take(from sender: PeerID) -> [Message] {
        let taken = messages.filter { $0.packet.sender == sender }
        if !taken.isEmpty {
            messages.removeAll { $0.packet.sender == sender }
        }
        return taken
    }

    /// Drops the messages that expired by `now`, and returns how many.
    mutating func removeExpired(at now: Duration) -> Int {
        let held = messages.count
        messages.removeAll { $0.expiry <= now }
        return held - messages.count
    }

    mutating func removeAll() {
        messages.removeAll()
    }

    /// Removes the oldest message of the links holding the most, and returns its link.
    private mutating func removeOldestFromTheFullestLink() -> Mesh.LinkID {
        var counts: [Mesh.LinkID: Int] = [:]
        for message in messages {
            counts[message.ingress, default: 0] += 1
        }
        let most = counts.values.max() ?? 0
        let index = messages.firstIndex { counts[$0.ingress] == most } ?? messages.startIndex
        return messages.remove(at: index).ingress
    }
}
