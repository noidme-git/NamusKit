import NamusFormat
import NamusSyntax
import Testing

/// The format vectors of the conformance corpus (spec 12.1.2) and the worked example of 6.11.
struct FormatVectorTests {
    @Test func theCorpusHasFormatVectors() throws {
        let vectors = try FormatCorpus.loadVectors()
        #expect(vectors.count >= 26)
    }

    @Test(arguments: FormatCorpus.vectors)
    func formatVector(_ vector: FormatCorpus.Vector) throws {
        let source = try vector.sourceFile()
        switch vector.outcome {
        case .formatted(let expectedPath):
            let expected = try FormatCorpus.vectorFile(expectedPath)
            #expect(text(CanonicalFormat.format(source)) == String(decoding: expected, as: UTF8.self))
            // FP1: the expected file is its own canonical form.
            let canonical = SourceFile(path: source.path, bytes: expected)
            #expect(text(CanonicalFormat.format(canonical)) == String(decoding: expected, as: UTF8.self))
            #expect(CanonicalFormat.check(canonical) == nil)
        case .refused(let code, let file, let span):
            let diagnostic = try #require(CanonicalFormat.check(source))
            #expect(diagnostic.code.description == code)
            #expect(diagnostic.file == file)
            guard case .span(let found)? = diagnostic.location else {
                Issue.record("\(vector.id): the diagnostic has no span")
                return
            }
            #expect([found.start, found.end, found.line, found.column] == span)
        }
    }

    @Test func theWorkedExampleFormatsAsShown() throws {
        let blocks = try FormatCorpus.codeBlocks(in: "6.11 A worked example")
        try #require(blocks.count == 2)
        let written = SourceFile(path: "Product.nms", text: blocks[0])
        #expect(text(CanonicalFormat.format(written)) == blocks[1])
        #expect(text(CanonicalFormat.format(SourceFile(path: "Product.nms", text: blocks[1]))) == blocks[1])
    }

    /// The formatted text, or the refusal's code and message.
    private func text(_ outcome: CanonicalFormat.Outcome) -> String {
        switch outcome {
        case .formatted(let bytes): String(decoding: bytes, as: UTF8.self)
        case .refused(let diagnostic): "refused: \(diagnostic.code) \(diagnostic.message)"
        }
    }
}
