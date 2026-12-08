import Foundation
import NamusKitWire

/// A deterministic random source (SplitMix64) for property-style tests: the same seed always generates the same
/// cases, so a failure names a case that can be run again.
struct SeededGenerator: RandomNumberGenerator {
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

    /// `count` random bytes.
    mutating func bytes(count: Int) -> Data {
        Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &self) })
    }

    /// Random bytes of a random length up to `maximumCount`, biased towards short ones where edge cases live.
    mutating func bytes(upTo maximumCount: Int) -> Data {
        let count = Bool.random(using: &self)
            ? Int.random(in: 0...min(4, maximumCount), using: &self)
            : Int.random(in: 0...maximumCount, using: &self)
        return bytes(count: count)
    }

    /// A random string mixing ASCII, controls, two-, three- and four-byte UTF-8.
    mutating func string(upTo maximumCount: Int) -> String {
        let palette: [Unicode.Scalar] = ["a", "Z", "0", " ", "\"", "\\", "/", "\u{0}", "\u{1F}", "\u{7F}", "é", "€",
                                         "\u{2028}", "\u{FB33}", "😀", "\u{10FFFF}"]
        let count = Int.random(in: 0...maximumCount, using: &self)
        var scalars = String.UnicodeScalarView()
        for _ in 0..<count {
            scalars.append(palette[Int.random(in: 0..<palette.count, using: &self)])
        }
        return String(scalars)
    }

    /// A double from 2⁵³ up to 2⁶⁴, positive or negative, spread evenly over its binades: every double there is a
    /// whole number, and most have no shorter decimal than one that isn't their exact value.
    mutating func largeWholeDouble() -> Double {
        let magnitude = Double(
            sign: .plus,
            exponent: Int.random(in: 53...63, using: &self),
            significand: Double.random(in: 1..<2, using: &self)
        )
        return Bool.random(using: &self) ? magnitude : -magnitude
    }

    /// A random JSON value nested up to `depth` deep: any finite double, small integers, strings from
    /// `string(upTo:)`, and arrays and objects of up to four members.
    mutating func jsonValue(depth: Int) -> JSONValue {
        switch Int.random(in: 0..<(depth > 0 ? 7 : 5), using: &self) {
        case 0: return .null
        case 1: return .bool(Bool.random(using: &self))
        case 2:
            let number = Double(bitPattern: next())
            return .number(number.isFinite ? number : Double(Int32.random(in: .min ... .max, using: &self)))
        case 3: return .number(Double(Int.random(in: -1_000...1_000, using: &self)))
        case 4: return .string(string(upTo: 12))
        case 5:
            let count = Int.random(in: 0...4, using: &self)
            return .array((0..<count).map { _ in jsonValue(depth: depth - 1) })
        default:
            var object: [String: JSONValue] = [:]
            for _ in 0..<Int.random(in: 0...4, using: &self) {
                object[string(upTo: 6)] = jsonValue(depth: depth - 1)
            }
            return .object(object)
        }
    }

    /// `whole` cut into consecutive pieces of random sizes, empty pieces included.
    mutating func chunks(of whole: Data, maximumChunkLength: Int) -> [Data] {
        var pieces: [Data] = []
        var start = 0
        while start < whole.count {
            let length = Int.random(in: 0...maximumChunkLength, using: &self)
            let end = min(whole.count, start + length)
            pieces.append(whole.subdata(in: start..<end))
            start = end
        }
        return pieces
    }
}
