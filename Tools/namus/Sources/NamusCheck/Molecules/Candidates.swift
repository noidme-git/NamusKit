/// The candidates of a name nothing declares at its place (spec 7.5): the names the place has, each once, nearest
/// first, at most 8, and how the message ends.
struct Candidates: Sendable {
    /// The most names a diagnostic lists.
    static let limit = 8

    /// The names, nearest first: by the fewest edits, with ASCII letter case ignored, then in code point order.
    let names: [String]
    /// The first name's distance from the name written.
    private let nearest: Int?
    /// How many Unicode scalars the name written has.
    private let length: Int

    /// The candidates for `written` among `names`.
    init(for written: String, among names: some Sequence<String>) {
        let written = Self.folded(written)
        let ranked = Set(names).map { (name: $0, distance: Self.distance(written, Self.folded($0))) }
            .sorted { lhs, rhs in
                lhs.distance != rhs.distance
                    ? lhs.distance < rhs.distance
                    : lhs.name.unicodeScalars.lexicographicallyPrecedes(rhs.name.unicodeScalars)
            }
            .prefix(Self.limit)
        self.names = ranked.map(\.name)
        nearest = ranked.first?.distance
        length = written.count
    }

    /// How the message ends: `Did you mean X?` when the first name is at most max(1, ⌊n / 3⌋) edits away, and
    /// otherwise `The nearest name is X.`; nil when there are no names.
    var ending: String? {
        guard let first = names.first, let nearest else { return nil }
        return nearest <= max(1, length / 3) ? "Did you mean \(first)?" : "The nearest name is \(first)."
    }

    /// The message `sentence`, then the ending when there is one: a sentence about a name nothing declares, and the
    /// nearest name.
    func message(_ sentence: String) -> String {
        ending.map { sentence + " " + $0 } ?? sentence
    }

    /// The name's Unicode scalars, with the ASCII capitals made small.
    private static func folded(_ name: String) -> [UInt32] {
        name.unicodeScalars.map { ("A"..."Z").contains($0) ? $0.value + 32 : $0.value }
    }

    /// The fewest single-scalar insertions, deletions and substitutions that turn `source` into `target`.
    private static func distance(_ source: [UInt32], _ target: [UInt32]) -> Int {
        var previous = Array(0...target.count)
        for (row, scalar) in source.enumerated() {
            var current = [row + 1]
            for (column, other) in target.enumerated() {
                current.append(min(previous[column + 1] + 1, current[column] + 1,
                                   previous[column] + (scalar == other ? 0 : 1)))
            }
            previous = current
        }
        return previous[target.count]
    }
}
