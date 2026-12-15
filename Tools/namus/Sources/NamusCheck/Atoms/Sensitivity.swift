/// What makes a value sensitive (spec 8.6, 0.1 §4), kept by where the knowledge lives: in a declaration the IR
/// carries, in a mark only the compiler reads, or in the status values of sensitive sources. Every operator and
/// function carries it, so a value is as sensitive as everything it reads, joined.
struct Sensitivity: Hashable, Sendable {
    /// Whether something the IR marks sensitive made the value: sensitive state, a sensitive field, or the result of
    /// a sensitive source. The rules of the IR (8.12) see such a value as sensitive too.
    var isCarried = false
    /// Whether something only the compiler knows to be sensitive made the value: a parameter marked `sensitive`, or
    /// the result of an endpoint an action calls (8.6, 11.4).
    var isMarked = false
    /// The sensitive sources whose status values made the value (8.6): a phase, an error kind, `hasMore` or
    /// `isRefreshing`, which the IR makes plain.
    var statuses: Set<String> = []

    /// A value nothing sensitive made.
    static let plain = Sensitivity()
    /// A value the IR marks sensitive.
    static let carried = Sensitivity(isCarried: true)
    /// A value only the compiler knows is sensitive.
    static let marked = Sensitivity(isMarked: true)

    /// Whether the value is sensitive.
    var isSensitive: Bool { isCarried || isMarked || !statuses.isEmpty }

    /// Adds what makes `other` sensitive.
    mutating func join(_ other: Sensitivity) {
        isCarried = isCarried || other.isCarried
        isMarked = isMarked || other.isMarked
        statuses.formUnion(other.statuses)
    }

    /// What makes this or `other` sensitive.
    func joined(_ other: Sensitivity) -> Sensitivity {
        var joined = self
        joined.join(other)
        return joined
    }

    /// Whether a decision this sensitive is made only from the source `source` (8.6): it would be plain if the status
    /// values of `source` were.
    func isMadeOnly(from source: String) -> Bool {
        !isCarried && !isMarked && statuses.subtracting([source]).isEmpty
    }
}
