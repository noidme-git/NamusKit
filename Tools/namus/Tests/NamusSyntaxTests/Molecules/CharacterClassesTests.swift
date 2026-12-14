import Testing
@testable import NamusSyntax

/// The character lists of 4.2 and 4.3 against the spec's own text, over every code point.
struct CharacterClassesTests {
    /// The code points a text names, as `U+0000` or `U+0000..U+0008`.
    private func codePoints(in text: some StringProtocol) -> Set<UInt32> {
        var points = Set<UInt32>()
        let words = text.split { $0.isWhitespace || $0 == "," || $0 == ";" || $0 == "(" || $0 == ")" }
        for word in words where word.hasPrefix("U+") {
            let bounds = word.split(separator: "..").compactMap { UInt32($0.dropFirst(2), radix: 16) }
            guard let low = bounds.first, let high = bounds.last else { continue }
            points.formUnion(low...high)
        }
        return points
    }

    @Test func theForbiddenCharactersAreTheListOf4Point2() throws {
        let listed = codePoints(in: try #require(Specification.codeBlocks(in: "4.2 Forbidden characters").first))
        #expect(listed.count == 80)
        let wrong = (0...0x10FFFF as ClosedRange<UInt32>)
            .filter { CharacterClasses.isForbidden($0) != listed.contains($0) }
        #expect(wrong.isEmpty)
    }

    @Test func theDefaultIgnorableCodePointsAreTheListOf4Point3() throws {
        let listed = codePoints(in: try #require(Specification.codeBlocks(in: "4.3 Invisible characters").first))
        let wrong = (0...0x10FFFF as ClosedRange<UInt32>)
            .filter { CharacterClasses.isDefaultIgnorable($0) != listed.contains($0) }
        #expect(wrong.isEmpty)
    }

    @Test func theInvisibleCharactersAStringMayHoldRawAreThe4Point3TablesRow() throws {
        let row = try #require(Specification.section("4.3 Invisible characters")
            .first { $0.hasPrefix("| string literal") })
        let column = row.split(separator: "|")[1]
        let listed = codePoints(in: column)
        let wrong = (0...0x10FFFF as ClosedRange<UInt32>)
            .filter { CharacterClasses.isAllowedRawInString($0) != listed.contains($0) }
        #expect(wrong.isEmpty)
    }

    @Test func aCodePointIsWrittenAsTheSpecWritesIt() {
        #expect(CharacterClasses.written(0x202E) == "U+202E")
        #expect(CharacterClasses.written(0xAD) == "U+00AD")
        #expect(CharacterClasses.written(0xE0100) == "U+E0100")
    }
}
