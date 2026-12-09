import Foundation

/// The datagrams waiting to be written on one link, most urgent first, within a byte budget.
///
/// What's queued together, such as a packet's fragments, stays together: it's taken whole or refused whole, and once
/// its first datagram is written nothing goes ahead of the rest, and it isn't dropped to make room. Within one
/// urgency, datagrams go in the order they were queued. Only relays are ever dropped to make room: this device's own
/// messages and announces, once taken, are written.
struct LinkQueue: Sendable {
    /// How urgent a write is; earlier cases go first.
    enum Urgency: Int, Comparable, Sendable {
        /// Announces: they keep links bound and peers known.
        case control
        /// This device's own messages.
        case local
        /// Packets relayed for others.
        case relayed

        static func < (lhs: Urgency, rhs: Urgency) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    private struct Unit {
        var urgency: Urgency
        var datagrams: [Data]
        var nextIndex = 0
        var byteCount: Int

        var hasStarted: Bool {
            nextIndex > 0
        }
    }

    /// What became of datagrams offered to the queue.
    enum Outcome: Equatable, Sendable {
        /// Queued, after dropping `droppedRelays` relays that hadn't started, to make room.
        case queued(droppedRelays: Int)
        /// Refused: they don't fit, even once every relay this urgency may drop is dropped.
        case refused
    }

    private var units: [Unit] = []
    /// The bytes waiting, across every unit.
    private(set) var byteCount = 0
    let capacity: Int

    init(capacity: Int) {
        self.capacity = max(0, capacity)
    }

    var isEmpty: Bool {
        units.isEmpty
    }

    /// Queues `datagrams` together, dropping relays that haven't started to make room when what's queued is more
    /// urgent than a relay; refuses them when they don't fit even so.
    mutating func enqueue(_ datagrams: [Data], urgency: Urgency) -> Outcome {
        let size = datagrams.reduce(0) { $0 + $1.count }
        guard !datagrams.isEmpty, size <= capacity else { return .refused }
        let floor = units.first?.hasStarted == true ? 1 : 0
        let insertion = max(floor, units.lastIndex { $0.urgency <= urgency }.map { $0 + 1 } ?? 0)
        var freed = 0
        var victims: [Int] = []
        if byteCount + size > capacity {
            for index in units.indices.reversed()
            where index >= insertion && units[index].urgency == .relayed && urgency < .relayed {
                victims.append(index)
                freed += units[index].byteCount
                if byteCount - freed + size <= capacity { break }
            }
            guard byteCount - freed + size <= capacity else { return .refused }
        }
        // Victims run from the back and all sit after the insertion point, so the indices stay valid.
        for index in victims {
            units.remove(at: index)
        }
        byteCount -= freed
        units.insert(Unit(urgency: urgency, datagrams: datagrams, byteCount: size), at: insertion)
        byteCount += size
        return .queued(droppedRelays: victims.count)
    }

    /// Takes the next datagram to write.
    mutating func dequeue() -> Data? {
        guard !units.isEmpty else { return nil }
        let datagram = units[0].datagrams[units[0].nextIndex]
        units[0].nextIndex += 1
        units[0].byteCount -= datagram.count
        byteCount -= datagram.count
        if units[0].nextIndex == units[0].datagrams.count {
            units.removeFirst()
        }
        return datagram
    }

    mutating func removeAll() {
        units.removeAll()
        byteCount = 0
    }
}
