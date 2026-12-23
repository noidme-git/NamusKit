import Foundation
import NamusKitIdentity

/// Events a messenger keeps until what they need arrives: changes to a message that hasn't come yet, and events for
/// a group its membership doesn't hold yet, or doesn't admit their sender to yet.
///
/// Anyone who can seal to this device can send such events, so what's kept is bounded twice. Changes to one message
/// are merged: from each sender, only the latest edit, the latest reaction and one deletion are kept, since only the
/// latest of each can count. And all that's kept is capped by count and by size; past either cap, the oldest goes.
/// Nothing kept here has been answered, so whatever goes, or is lost with the memory it's kept in, can come again
/// from its sender's outbox: it does when it went over a link that doesn't keep what it accepts, or when that outbox
/// sets a redelivery delay.
struct HeldEvents {
    /// What a held event waits for.
    enum Wait: Hashable {
        /// The message with this ID in this conversation.
        case message(Conversation.ID, Message.ID)
        /// The group, held by the membership and admitting the sender.
        case group(String)
    }

    /// One event kept, and what it waits for.
    struct Entry {
        var event: Event
        var sender: PublicIdentity
        /// The event's size, as it arrived.
        var byteCount: Int
        /// What the sender policy said of the sender when it arrived, for its answer once it's taken in.
        var decision: SenderDecision
        /// When it was kept, among the others: the oldest goes first.
        fileprivate var sequence: Int
    }

    /// Which entry an event takes: one per kind of change from each sender for a message, and one per event for a
    /// group.
    private enum Slot: Hashable {
        case edit(Fingerprint)
        case deletion(Fingerprint)
        case reaction(Fingerprint)
        case event(Fingerprint, String)
    }

    /// The most events kept.
    let maximumCount: Int
    /// The most bytes kept, counting each event's size as it arrived.
    let maximumByteCount: Int

    /// How many events are kept.
    private(set) var count = 0
    /// How many bytes the events kept take.
    private(set) var byteCount = 0
    private var entries: [Wait: [Slot: Entry]] = [:]
    private var nextSequence = 0

    /// Creates an empty store of held events with these caps.
    init(maximumCount: Int, maximumByteCount: Int) {
        self.maximumCount = maximumCount
        self.maximumByteCount = maximumByteCount
    }

    /// Keeps `event` until `wait` is met. A change replaces the one of its kind from the same sender unless that's
    /// as recent; a copy of a group's event kept already is left as it is.
    ///
    /// - Returns: How many events kept before were forgotten to stay within the caps.
    @discardableResult
    mutating func hold(
        _ event: Event,
        from sender: PublicIdentity,
        byteCount: Int,
        decision: SenderDecision,
        until wait: Wait
    ) -> Int {
        let slot = Self.slot(for: event, from: sender.fingerprint, waiting: wait)
        if let kept = entries[wait]?[slot] {
            guard case .message = wait, kept.event.date < event.date else { return 0 }
            remove(slot, of: wait)
        }
        entries[wait, default: [:]][slot] = Entry(
            event: event,
            sender: sender,
            byteCount: byteCount,
            decision: decision,
            sequence: nextSequence
        )
        nextSequence &+= 1
        count += 1
        self.byteCount += byteCount
        var forgotten = 0
        while count > maximumCount || self.byteCount > maximumByteCount {
            removeOldest()
            forgotten += 1
        }
        return forgotten
    }

    /// The groups events are kept for.
    var groups: Set<String> {
        Set(entries.keys.compactMap { wait in
            guard case .group(let group) = wait else { return nil }
            return group
        })
    }

    /// The events kept for `wait`, oldest first, which are forgotten.
    mutating func take(_ wait: Wait) -> [Entry] {
        guard let slots = entries.removeValue(forKey: wait) else { return [] }
        count -= slots.count
        byteCount -= slots.values.reduce(0) { $0 + $1.byteCount }
        return slots.values.sorted { $0.sequence < $1.sequence }
    }

    /// The events kept for any of `waits`, oldest first, which are forgotten.
    mutating func take(_ waits: [Wait]) -> [Entry] {
        waits.flatMap { take($0) }.sorted { $0.sequence < $1.sequence }
    }

    /// Forgets the changes kept for messages of `conversationID`, as when it's removed.
    mutating func removeAll(in conversationID: Conversation.ID) {
        for wait in entries.keys {
            if case .message(conversationID, _) = wait {
                _ = take(wait)
            }
        }
    }

    // MARK: Internals

    private static func slot(for event: Event, from sender: Fingerprint, waiting wait: Wait) -> Slot {
        guard case .message = wait else { return .event(sender, event.id) }
        switch event.content {
        case .edit: return .edit(sender)
        case .deletion: return .deletion(sender)
        case .reaction: return .reaction(sender)
        case .message, .receipt, .unknown: return .event(sender, event.id)
        }
    }

    private mutating func remove(_ slot: Slot, of wait: Wait) {
        guard let entry = entries[wait]?.removeValue(forKey: slot) else { return }
        if entries[wait]?.isEmpty == true {
            entries[wait] = nil
        }
        count -= 1
        byteCount -= entry.byteCount
    }

    private mutating func removeOldest() {
        var oldest: (key: (wait: Wait, slot: Slot), sequence: Int)?
        for (wait, slots) in entries {
            for (slot, entry) in slots where entry.sequence < oldest?.sequence ?? .max {
                oldest = ((wait, slot), entry.sequence)
            }
        }
        guard let oldest else { return }
        remove(oldest.key.slot, of: oldest.key.wait)
    }
}
