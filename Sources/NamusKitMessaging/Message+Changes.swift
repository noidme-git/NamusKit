import Foundation
import NamusKitIdentity
import NamusKitSync

extension Message {
    /// Deletes the message for everyone: its body and reactions go.
    mutating func markDeleted() {
        isDeleted = true
        body = Body(text: "")
        reactions = []
    }

    /// Sets `author`'s reaction to `emoji`, or takes it back for nil, unless theirs is as recent already.
    ///
    /// - Returns: Whether anything changed.
    mutating func setReaction(_ emoji: String?, by author: Fingerprint, at date: Date) -> Bool {
        let index = reactions.firstIndex { $0.author == author }
        if let index {
            guard reactions[index].date < date else { return false }
            reactions.remove(at: index)
        }
        if let emoji {
            reactions.append(Reaction(author: author, emoji: emoji, date: date))
        }
        return index != nil || emoji != nil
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

    /// Applies an edit from `author`, unless the message is deleted or shows a later edit already.
    ///
    /// - Returns: Whether anything changed.
    /// - Throws: ``MessagingError/notEditable`` when `author` didn't write the message.
    mutating func applyEdit(_ text: String, by author: Fingerprint, at date: Date) throws(MessagingError) -> Bool {
        guard self.author == author, direction == .incoming else { throw .notEditable }
        guard !isDeleted, editDate.map({ $0 < date }) ?? true else { return false }
        body.text = text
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
