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
    checkProperty(cases: cases, seed: seed, generate: generate, violation: { holds($0) ? nil : "" },
                  sourceLocation: sourceLocation)
}

/// Checks that `violation` finds nothing wrong with `cases` inputs that `generate` makes from `seed`, and records the
/// first input it finds something wrong with, made small, with the seed and what is wrong, unless that is empty. It
/// checks no more inputs after a failure.
package func checkProperty<Element>(
    cases: Int,
    seed: UInt64,
    generate: (inout SeededRandom) -> [Element],
    violation: ([Element]) -> String?,
    sourceLocation: SourceLocation = #_sourceLocation
) {
    var random = SeededRandom(seed: seed)
    for number in 0..<cases {
        let input = generate(&random)
        guard violation(input) != nil else { continue }
        let small = minimized(input) { violation($0) != nil }
        let reason = violation(small).map { $0.isEmpty ? "" : ": " + $0 } ?? ""
        Issue.record("Case \(number) of seed \(seed) fails\(reason); made small: \(small)", sourceLocation: sourceLocation)
        return
    }
}
