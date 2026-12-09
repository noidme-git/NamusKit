import Foundation

// What the mesh draws from its random number generator: the system's secure one in apps, a seeded one in tests.
// Packet IDs, peer ID nonces and link challenges come from it, so outside tests nobody can guess the next one.
extension RandomNumberGenerator {
    /// A number from 0 up to, but not including, 1, worked out from ``next()`` alone, so a seeded generator gives the
    /// same numbers on every toolchain.
    mutating func nextUnit() -> Double {
        Double(next() >> 11) * 0x1.0p-53
    }

    /// A duration within `range`.
    mutating func duration(in range: ClosedRange<Duration>) -> Duration {
        guard range.lowerBound < range.upperBound else { return range.lowerBound }
        return range.lowerBound + (range.upperBound - range.lowerBound) * nextUnit()
    }

    /// `count` random bytes.
    mutating func bytes(count: Int) -> Data {
        var bytes = Data(capacity: count + 8)
        while bytes.count < count {
            withUnsafeBytes(of: next().bigEndian) { bytes.append(contentsOf: $0) }
        }
        return Data(bytes.prefix(count))
    }
}
