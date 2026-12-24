/// Something a deletion (NIP-09) takes down: one event, by its ID, or every version at an address up to the deletion's
/// date.
///
/// ```swift
/// let posted: [DeletionTarget: Set<URL>] = [
///     .address(listing): [appRelay, mirror],
///     .event(note.id, kind: note.kind): [appRelay]
/// ]
/// ```
///
/// A deletion names neither a deletion, which would bring back what that one took down, nor another author's address:
/// ``UnsignedEvent/deletion(of:kinds:addresses:by:reason:createdAt:)`` refuses them, and a wipe's deletion step leaves
/// them out.
public enum DeletionTarget: Sendable, Hashable {
    /// The event with this ID, of this kind: a deletion names it in an `e` tag, and its kind in a `k` tag.
    case event(Event.ID, kind: Event.Kind)

    /// Every version at this address up to the deletion's date: a deletion names it in an `a` tag, and its kind in a
    /// `k` tag.
    case address(Event.Address)
}

extension DeletionTarget {
    /// Whether a deletion by `author` may name this: neither a deletion nor another author's address.
    func isNameable(by author: PublicKey) -> Bool {
        switch self {
        case .event(_, let kind): kind != .deletion
        case .address(let address): address.author == author
        }
    }
}
