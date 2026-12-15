/// Where a block of action statements stands (spec 8.11.3): whether an effect that finishes later may stand at its
/// top level, whether it is the block of an action `if`, and how deeply the IR list it lowers to is nested.
struct ActionPlace: Sendable {
    /// Whether an effect that finishes later may stand at the top level: in the block of an `action`, an `on`
    /// handler or an alert button, and as the effect of a `do`. Anywhere else it is D32.
    var allowsLaterEffect: Bool
    /// Whether the block is an action `if`'s, which runs whole only if no statement in it follows one that waits
    /// (D43).
    var isCondition = false
    /// The depth of the IR list the statements lower into, counted from 1 as 11.10 counts it (9.8).
    var depth: Int

    /// The block of an `action`, an `on` handler or an alert button, whose list is at depth 1.
    static let top = ActionPlace(allowsLaterEffect: true, depth: 1)

    /// A block whose statements lower into a list one level deeper than this place's: a `then`, a `catch` or a
    /// `finally`.
    var nested: ActionPlace {
        ActionPlace(allowsLaterEffect: false, depth: depth + 1)
    }

    /// The block of an action `if` here, whose statements lower into this place's list.
    var condition: ActionPlace {
        ActionPlace(allowsLaterEffect: false, isCondition: true, depth: depth)
    }
}
