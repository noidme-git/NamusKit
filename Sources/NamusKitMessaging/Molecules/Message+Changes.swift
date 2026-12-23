import Foundation
import NamusKitIdentity
import NamusKitSync

extension Message {
    /// Deletes the message for everyone: its body and reactions go.
    mutating func markDeleted() {
        isDeleted = true
        body = Body(text: "")
        reactions = []
        reactionRemovals = [:]
    }

    /// Sets `author`'s reaction to `emoji`, or takes it back for nil, unless they reacted or took a reaction back
    /// as recently already.
    ///
    /// A take-back is remembered by its date, so an older reaction that arrives after it stays out.
    ///
    /// - Returns: Whether anything changed, the date of a take-back included.
    mutating func setReaction(_ emoji: String?, by author: Fingerprint, at date: Date) -> Bool {
        let index = reactions.firstIndex { $0.author == author }
        let latest = max(index.map { reactions[$0].date } ?? .distantPast, reactionRemovals[author] ?? .distantPast)
        guard latest < date else { return false }
        if let index {
            reactions.remove(at: index)
        }
        if let emoji {
            reactions.append(Reaction(author: author, emoji: emoji, date: date))
            reactionRemovals[author] = nil
        } else {
            reactionRemovals[author] = date
        }
        return true
    }

    /// Merges `state` into `participant`'s delivery state, for a participant the message went to.
    ///
    /// - Returns: Whether the state changed.
    mutating func mergeDeliveryState(_ state: DeliveryState, for participant: Fingerprint) -> Bool {
        guard direction == .outgoing, let current = deliveryStates[participant] else { return false }
        let merged = current.merging(state)
        guard merged != current else { return false }
        deliveryStates[participant] = merged
        return true
    }

    /// Whether an edit may leave the message with `part`: not when it's a step of an offer, whose part is of
    /// `offerKind`, nor when it would become one, as a step is answered or withdrawn but never edited.
    func admitsEdit(to part: Part?, offerKind: Part.Kind) -> Bool {
        body.part?.kind != offerKind && part?.kind != offerKind
    }

    /// Applies an edit from `author`, which replaces the text and the part, unless the message is deleted or shows a
    /// later edit already.
    ///
    /// - Returns: Whether anything changed.
    /// - Throws: ``MessagingError/notEditable`` when `author` didn't write the message.
    mutating func applyEdit(
        _ text: String,
        part: Part?,
        by author: Fingerprint,
        at date: Date
    ) throws(MessagingError) -> Bool {
        guard self.author == author, direction == .incoming else { throw .notEditable }
        guard !isDeleted, editDate.map({ $0 < date }) ?? true else { return false }
        body.text = text
        body.part = part
        editDate = date
        return true
    }

    /// Applies a deletion for everyone from `author`, unless the message is deleted already.
    ///
    /// - Returns: Whether anything changed.
    /// - Throws: ``MessagingError/notEditable`` when `author` didn't write the message.
    mutating func applyDeletion(by author: Fingerprint) throws(MessagingError) -> Bool {
        guard self.author == author, direction == .incoming else { throw .notEditable }
        guard !isDeleted else { return false }
        markDeleted()
        return true
    }
}
