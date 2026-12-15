/// A seeded source of random numbers (SplitMix64), so a property test runs the same cases on every run and a
/// failure names the seed that finds it again.
package struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    /// A source that `seed` starts.
    package init(seed: UInt64) {
        state = seed
    }

    /// The next number.
    package mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }
}
