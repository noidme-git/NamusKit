import Testing

/// A seeded source of random numbers (SplitMix64), so a property test runs the same cases on every run and a
/// failure names the seed that finds it again.
struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}

/// A smaller input that still fails, found by taking out runs of elements, halving the run length each round, so a
/// failing case is reported small enough to read.
func minimized<Element>(_ input: [Element], while fails: ([Element]) -> Bool) -> [Element] {
    var current = input
    var length = max(current.count / 2, 1)
    while true {
        var start = 0
        var removed = false
        while start < current.count {
            var candidate = current
            candidate.removeSubrange(start..<min(start + length, current.count))
            if fails(candidate) {
                current = candidate
                removed = true
            } else {
                start += length
            }
        }
        if removed { continue }
        if length == 1 { return current }
        length /= 2
    }
}

/// Checks that `holds` is true for `cases` inputs that `generate` makes from `seed`, and records the first input it
/// is false for, made small, with the seed. It checks no more inputs after a failure.
func checkProperty<Element>(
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
