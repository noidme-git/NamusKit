import NamusTestSupport
import Testing
@testable import NamusSyntax

/// The decoder against the standard library's own UTF-8 decoding, over random bytes that lean towards the edges of
/// the encoding: lead bytes, continuation bytes, surrogates, overlong forms and values past U+10FFFF.
struct UTF8DecodingPropertyTests {
    private static let cases = 4_000

    /// Bytes from pieces that sit at the encoding's edges, mixed with random bytes.
    private static func edgyBytes(using random: inout SeededRandom) -> [UInt8] {
        let pieces: [[UInt8]] = [
            [0x41], [0x7F], [0x80], [0xBF], [0xC0, 0x80], [0xC1, 0xBF], [0xC2, 0x80], [0xDF, 0xBF],
            [0xE0, 0x80, 0x80], [0xE0, 0xA0, 0x80], [0xED, 0x9F, 0xBF], [0xED, 0xA0, 0x80], [0xEF, 0xBF, 0xBF],
            [0xF0, 0x8F, 0xBF, 0xBF], [0xF0, 0x90, 0x80, 0x80], [0xF4, 0x8F, 0xBF, 0xBF], [0xF4, 0x90, 0x80, 0x80],
            [0xF5, 0x80, 0x80, 0x80], [0xF8], [0xFF], [0xE2, 0x82], [0xF0, 0x9F, 0x98], [0xE0, 0xA4, 0x95]
        ]
        var bytes: [UInt8] = []
        for _ in 0..<Int.random(in: 0...12, using: &random) {
            if Bool.random(using: &random) {
                bytes += pieces.randomElement(using: &random) ?? []
            } else {
                bytes.append(UInt8.random(in: 0...255, using: &random))
            }
        }
        return bytes
    }

    /// The scalars the decoder reads, each ill-formed subpart read as U+FFFD.
    private static func decodedScalars(_ bytes: [UInt8]) -> [UInt32] {
        var scalars: [UInt32] = []
        var offset = 0
        while offset < bytes.count {
            let step = UTF8Decoding.step(in: bytes, at: offset)
            scalars.append(step.scalar ?? 0xFFFD)
            offset += step.length
        }
        return scalars
    }

    @Test func bytesAreWellFormedExactlyWhenTheStandardLibraryAgrees() {
        checkProperty(cases: Self.cases, seed: 1, generate: Self.edgyBytes) { bytes in
            (UTF8Decoding.firstIllFormedOffset(in: bytes) == nil) == (String(validating: bytes, as: UTF8.self) != nil)
        }
    }

    @Test func eachIllFormedSubpartIsOneReplacementAsTheStandardLibraryReadsIt() {
        checkProperty(cases: Self.cases, seed: 2, generate: Self.edgyBytes) { bytes in
            Self.decodedScalars(bytes) == String(decoding: bytes, as: UTF8.self).unicodeScalars.map(\.value)
        }
    }

    @Test func theFirstIllFormedOffsetIsWhereTheFirstIllFormedSubpartStarts() {
        checkProperty(cases: Self.cases, seed: 3, generate: Self.edgyBytes) { bytes in
            var offset = 0
            while offset < bytes.count {
                let step = UTF8Decoding.step(in: bytes, at: offset)
                if step.scalar == nil { return UTF8Decoding.firstIllFormedOffset(in: bytes) == offset }
                offset += step.length
            }
            return UTF8Decoding.firstIllFormedOffset(in: bytes) == nil
        }
    }
}
