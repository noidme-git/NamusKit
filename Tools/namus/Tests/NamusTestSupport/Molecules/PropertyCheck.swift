import Testing

/// Checks that `holds` is true for `cases` inputs that `generate` makes from `seed`, and records the first input it
/// is false for, made small, with the seed. It checks no more inputs after a failure.
package func checkProperty<Element>(
    cases: Int,
    seed: UInt64,
    generate: (inout SeededRandom) -> [Element],
    holds: ([Element]) -> Bool,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    var random = SeededRandom(seed: seed)
    for number in 0..<cases {
        let input = generate(&random)
        guard !holds(input) else { continue }
        let small = minimized(input) { !holds($0) }
        Issue.record("Case \(number) of seed \(seed) fails; made small: \(small)", sourceLocation: sourceLocation)
        return
    }
}
