import Foundation

/// A random number generator that gives the same numbers for the same seed, so a test that needs random-looking input
/// can repeat it exactly.
///
/// Pass it wherever an API takes `using:` a generator:
///
/// ```swift
/// var random = SeededRandomNumberGenerator(seed: 42)
/// let delays = (0..<5).map { _ in Double.random(in: 0..<1, using: &random) }
/// let payload = random.nextBytes(count: 1_024)
/// ```
///
/// ``next()`` and ``nextBytes(count:)`` give the same values for a seed on every run, platform and Swift version, so
/// they're safe to pin in golden tests. Values the standard library derives from them, such as
/// `Double.random(in:using:)` or `shuffled(using:)`, repeat on every run with one toolchain, but its algorithms may
/// change between Swift versions, so don't hard-code them.
///
/// It's SplitMix64: fast and well spread, and not for cryptography, since anyone who sees a few numbers can work out
/// the rest.
public struct SeededRandomNumberGenerator: RandomNumberGenerator, Sendable {
    private var state: UInt64

    /// Creates a generator whose numbers follow from `seed`.
    ///
    /// - Parameter seed: Where the sequence starts. Each seed gives its own sequence.
    public init(seed: UInt64) {
        state = seed
    }

    /// The next 64 random bits.
    public mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var mixed = state
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        return mixed ^ (mixed >> 31)
    }

    /// The next `count` random bytes.
    ///
    /// - Parameter count: How many bytes to give.
    /// - Precondition: `count` isn't negative.
    public mutating func nextBytes(count: Int) -> Data {
        precondition(count >= 0, "A byte count can't be negative.")
        var bytes = Data(capacity: count)
        while bytes.count < count {
            withUnsafeBytes(of: next().littleEndian) { word in
                bytes.append(contentsOf: word.prefix(count - bytes.count))
            }
        }
        return bytes
    }
}
