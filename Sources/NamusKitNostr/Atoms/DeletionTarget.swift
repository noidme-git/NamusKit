/// Something a deletion (NIP-09) takes down: one event, by its ID, or every version at an address up to the deletion's
/// date.
///
/// ```swift
/// let posted: [DeletionTarget: Set<URL>] = [
///     .address(listing): [appRelay, mirror],
///     .event(note.id, kind: note.kind): [appRelay]
/// ]
/// ```
public enum DeletionTarget: Sendable, Hashable {
    /// The event with this ID, of this kind: a deletion names it in an `e` tag, and its kind in a `k` tag.
    case event(Event.ID, kind: Event.Kind)

    /// Every version at this address up to the deletion's date: a deletion names it in an `a` tag, and its kind in a
    /// `k` tag.
    case address(Event.Address)
}
