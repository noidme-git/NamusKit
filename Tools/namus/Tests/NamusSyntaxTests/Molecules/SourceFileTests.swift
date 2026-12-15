import Testing
@testable import NamusSyntax

/// A source file's positions: lines end at LF or CR LF, columns count Unicode scalars (spec 3.6).
struct SourceFileTests {
    @Test func theFirstByteIsLineOneColumnOne() {
        let span = SourceFile(path: "A.nms", text: "screen A() {}\n").span(0..<6)
        #expect((span.start, span.end, span.line, span.column) == (0, 6, 1, 1))
    }

    @Test func aLineStartsAfterEachLineFeed() {
        let file = SourceFile(path: "A.nms", text: "screen A() {\n  Text(\"a\")\n}\n")
        let view = file.span(15..<19)
        #expect((view.line, view.column) == (2, 3))
        let brace = file.span(25..<26)
        #expect((brace.line, brace.column) == (3, 1))
    }

    @Test func carriageReturnAndLineFeedEndOneLine() {
        let file = SourceFile(path: "A.nms", text: "a\r\nb\r\nc")
        #expect(file.span(3..<4).line == 2)
        #expect(file.span(6..<7).line == 3)
        #expect(file.span(6..<7).column == 1)
    }

    @Test func aCarriageReturnAloneEndsNoLine() {
        let file = SourceFile(path: "A.nms", text: "a\rb")
        let span = file.span(2..<3)
        #expect((span.line, span.column) == (1, 3))
    }

    @Test func columnsCountScalarsNotBytes() {
        // U+0915 U+093C is one letter written with two scalars of three bytes each; U+20B9 is one of three bytes.
        let file = SourceFile(path: "A.nms", text: "x = \"\u{915}\u{93C} \u{20B9}\" y")
        let last = file.span(17..<18)
        #expect((last.line, last.column) == (1, 12))
    }

    @Test func aTabIsOneColumn() {
        let span = SourceFile(path: "A.nms", text: "\t\tx").span(2..<3)
        #expect(span.column == 3)
    }

    @Test func theEndOfTheFileIsAnEmptySpanAtItsLength() {
        let file = SourceFile(path: "A.nms", text: "ab\ncd")
        let end = file.span(5..<5)
        #expect((end.start, end.end, end.line, end.column) == (5, 5, 2, 3))
    }

    @Test func illFormedBytesCountOneColumnForEachMaximalSubpart() {
        // E9 starts a three-byte sequence that "x" breaks: one ill-formed subpart, then "x".
        let file = SourceFile(path: "A.nms", bytes: [0x61, 0xE9, 0x78, 0x62])
        #expect(file.span(3..<4).column == 4)
    }

    @Test func theFileKeepsItsPathAndBytes() {
        let file = SourceFile(path: "screens/Home.nms", bytes: [0x61, 0x0A])
        #expect(file.path == "screens/Home.nms")
        #expect(file.bytes == [0x61, 0x0A])
    }
}

/// RFC 3629's well-formed sequences, and the maximal subparts of ill-formed ones.
struct UTF8DecodingTests {
    @Test(arguments: [
        ([0x41], 0x41, 1),
        ([0xC3, 0xA9], 0xE9, 2),
        ([0xE0, 0xA4, 0x95], 0x915, 3),
        ([0xF0, 0x9F, 0x8F, 0xB4], 0x1F3F4, 4),
        ([0xF4, 0x8F, 0xBF, 0xBF], 0x10FFFF, 4)
    ] as [([UInt8], UInt32, Int)])
    func wellFormedSequencesDecode(bytes: [UInt8], scalar: UInt32, length: Int) {
        #expect(UTF8Decoding.step(in: bytes, at: 0) == .init(scalar: scalar, length: length))
    }

    @Test(arguments: [
        ([0x80], 1),                    // a continuation byte alone
        ([0xC0, 0x80], 1),              // an overlong lead
        ([0xE0, 0x80, 0x80], 1),        // overlong: E0 needs A0..BF next
        ([0xED, 0xA0, 0x80], 1),        // a surrogate: ED needs 80..9F next
        ([0xF4, 0x90, 0x80, 0x80], 1),  // above U+10FFFF
        ([0xF5], 1),                    // no scalar starts with F5
        ([0xE2, 0x82], 2),              // a three-byte sequence cut short by the end
        ([0xF0, 0x9F, 0x8F, 0x41], 3)  // a four-byte sequence broken by "A"
    ] as [([UInt8], Int)])
    func illFormedSequencesTakeTheirMaximalSubpart(bytes: [UInt8], length: Int) {
        #expect(UTF8Decoding.step(in: bytes, at: 0) == .init(scalar: nil, length: length))
    }

    @Test func theFirstIllFormedByteIsFound() {
        #expect(UTF8Decoding.firstIllFormedOffset(in: Array("café".utf8)) == nil)
        #expect(UTF8Decoding.firstIllFormedOffset(in: [0x63, 0x61, 0x66, 0xE9, 0x22]) == 3)
    }
}
