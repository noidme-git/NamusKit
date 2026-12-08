/// Where the mesh's random numbers come from: the system's secure generator, or a seeded one so tests repeat.
///
/// Packet IDs and peer IDs come from it, so outside tests it's the system's: nobody can guess the next one.
struct Randomness: Sendable {
    private var seed: UInt64?

    /// The system's secure generator.
    static let system = Randomness(seed: nil)

    /// A generator that gives the same numbers for the same seed (SplitMix64).
    static func seeded(_ seed: UInt64) -> Randomness {
        Randomness(seed: seed)
    }

    /// The next 64 random bits.
    mutating func next() -> UInt64 {
        guard var state = seed else {
            var generator = SystemRandomNumberGenerator()
            return generator.next()
        }
        state &+= 0x9E37_79B9_7F4A_7C15
        seed = state
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// A number from 0 up to, but not including, 1.
    mutating func nextUnit() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    /// A duration within `range`.
    mutating func duration(in range: ClosedRange<Duration>) -> Duration {
        guard range.lowerBound < range.upperBound else { return range.lowerBound }
        return range.lowerBound + (range.upperBound - range.lowerBound) * nextUnit()
    }
}
