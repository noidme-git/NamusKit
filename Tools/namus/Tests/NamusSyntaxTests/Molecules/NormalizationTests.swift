import Foundation
import Testing
@testable import NamusSyntax

/// Normalization Form C with the Unicode 16.0.0 data (spec 4.4).
struct NormalizationTests {
    @Test(arguments: [
        ("cafe\u{301}", false),
        ("caf\u{E9}", true),
        ("\u{958}", false),
        ("\u{915}\u{93C}", true),
        ("\u{BC6}\u{BBE}", false),
        ("\u{BCA}", true),
        ("\u{1100}\u{1161}", false),
        ("\u{AC00}", true),
        ("\u{AC00}\u{11A8}", false),
        ("\u{AC01}", true),
        ("a\u{301}\u{316}", false),
        ("a\u{316}\u{301}", false),
        ("\u{E1}\u{316}", true),
        ("e\u{301}\u{301}", false),
        ("\u{E9}\u{301}", true),
        ("\u{212B}", false),
        ("\u{344}", false),
        ("=\u{338}", false),
        ("\u{F73}", false),
        ("\u{F71}\u{F72}", true),
        ("\u{F72}\u{F71}", false),
        ("\u{301}", true),
        ("", true),
        ("Hello, \u{20B9}499", true)
    ])
    func textIsInNFCExactlyWhenUAX15SaysSo(text: String, isNFC: Bool) {
        #expect(Normalization.isNFC(text) == isNFC)
    }

    @Test func theDataIsUnicode16() {
        // U+1ADD is unassigned in Unicode 16.0.0, so it has the combining class 0 and blocks the acute from the
        // `a`: the text is in NFC there, whatever a later version says.
        #expect(Normalization.isNFC("a\u{1ADD}\u{301}"))
    }

    @Test func theNFCFormComposesAfterOrdering() {
        #expect(Normalization.nfc([0x61, 0x301, 0x316]) == [0xE1, 0x316])
        #expect(Normalization.nfc([0x958]) == [0x915, 0x93C])
        #expect(Normalization.nfc([0xBC6, 0xBBE]) == [0xBCA])
        #expect(Normalization.nfc([0x1100, 0x1161, 0x11A8]) == [0xAC01])
    }

    @Test func marksAreOrderedAfterACharacterDecomposesIntoMarks() {
        // U+0F73 decomposes to two marks of classes 129 and 130, which go before the cedilla's 202.
        #expect(Normalization.nfc([0x327, 0xF73]) == [0xF71, 0xF72, 0x327])
        #expect(Normalization.nfc([0xF81, 0x327]) == [0xF71, 0xF80, 0x327])
    }

    @Test func theNFCFormIsUnicode16sOnEverySample() throws {
        let samples = NormalizationSamples.all.split(separator: ";")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        #expect(samples.count == 1_500)
        func scalars(_ text: some StringProtocol) -> [UInt32] {
            text.split(separator: " ").compactMap { UInt32($0, radix: 16) }
        }
        var wrong: [String] = []
        for sample in samples {
            let sides = sample.split(separator: ">")
            let input = scalars(try #require(sides.first))
            let expected = scalars(try #require(sides.last))
            let text = String(String.UnicodeScalarView(input.compactMap(Unicode.Scalar.init)))
            if Normalization.nfc(input) != expected || Normalization.isNFC(text) != (input == expected) {
                wrong.append(sample)
            }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
    }

    /// Code points where NFC has work to do: marks, characters that decompose and the pairs that compose.
    private static let pool: [UInt32] = [
        0x41, 0x61, 0x65, 0x6F, 0x3D, 0x3C, 0xC5, 0xE9, 0x212B, 0x2126, 0x300, 0x301, 0x302, 0x303, 0x308, 0x30A,
        0x316, 0x323, 0x327, 0x328, 0x31B, 0x338, 0x344, 0x345, 0x3B1, 0x313, 0x342, 0x1F00, 0x5D0, 0x5B7, 0x5BC,
        0x627, 0x653, 0x654, 0x655, 0x915, 0x93C, 0x958, 0x94D, 0xBC6, 0xBBE, 0xBD7, 0xBCA, 0xF71, 0xF72, 0xF73,
        0xF75, 0xF80, 0xF81, 0x1100, 0x1161, 0x11A8, 0xAC00, 0xAC01, 0x1E0A, 0x1E0C, 0x307, 0x3099, 0x304B,
        0x309A, 0x1D15E, 0x1D165
    ]

    private static func pooledScalars(using random: inout SeededRandom) -> [UInt32] {
        (0..<Int.random(in: 0...8, using: &random)).compactMap { _ in pool.randomElement(using: &random) }
    }

    private static func text(_ scalars: [UInt32]) -> String {
        String(String.UnicodeScalarView(scalars.compactMap(Unicode.Scalar.init)))
    }

    @Test func theNFCFormIsInNFC() {
        checkProperty(cases: 4_000, seed: 22, generate: Self.pooledScalars) { scalars in
            let once = Normalization.nfc(scalars)
            return Normalization.nfc(once) == once && Normalization.isNFC(Self.text(once))
        }
    }
}
