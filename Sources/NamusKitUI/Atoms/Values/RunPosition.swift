/// Where an item sits in a run of items from one author, so its bubble can join the ones beside it: a tail on the
/// run's first item, and tighter corners where it meets the next.
///
/// The app decides what breaks a run, such as another author, a new day, a long gap or a notice between items, and
/// passes the answer for the items on each side; the kit only draws it.
///
/// ```swift
/// RunPosition(continuesPrevious: previous?.author == item.author, continuesNext: next?.author == item.author)
/// ```
public enum RunPosition: Sendable, Hashable, CaseIterable {
    /// A run of one: the item neither continues the one before nor goes on into the next.
    case alone
    /// The first item of a run of two or more.
    case first
    /// Between the first and the last item of a run.
    case middle
    /// The last item of a run of two or more.
    case last

    /// The position of an item, from whether it continues the run of the item before it and whether the item after
    /// it continues its run.
    ///
    /// - Parameters:
    ///   - continuesPrevious: Whether the item before it is in the same run.
    ///   - continuesNext: Whether the item after it is in the same run.
    public init(continuesPrevious: Bool, continuesNext: Bool) {
        switch (continuesPrevious, continuesNext) {
        case (false, false): self = .alone
        case (false, true): self = .first
        case (true, true): self = .middle
        case (true, false): self = .last
        }
    }

    /// Whether the item before it is in the same run: for ``middle`` and ``last``. The kit's views read it to join the
    /// item's bubble to the one before.
    var continuesPrevious: Bool {
        self == .middle || self == .last
    }

    /// Whether the item after it is in the same run: for ``first`` and ``middle``. The kit's views read it to join the
    /// item's bubble to the one after.
    var continuesNext: Bool {
        self == .first || self == .middle
    }
}
