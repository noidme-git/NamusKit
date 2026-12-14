import Foundation
import Testing
@testable import NamusSyntax

/// Every `lex` vector of the conformance corpus (spec 12.1.1): a refused one gives its first lexical error, with
/// the same code, file and span; an accepted one gives exactly the bytes of its expected token listing.
struct LexVectorTests {
    @Test func theCorpusHasRefusedAndAcceptedLexVectors() throws {
        let vectors = try ConformanceVectors.load().filter { $0.kind == "lex" }
        let refused = vectors.filter { if case .refused = $0.outcome { true } else { false } }
        #expect(refused.count > 0)
        #expect(refused.count < vectors.count)
        #expect(ConformanceVectors.ofKind("lex").count == vectors.count)
    }

    @Test(arguments: ConformanceVectors.ofKind("lex"))
    func lexVector(_ vector: ConformanceVector) throws {
        let input = try vector.soleSourceFile()
        let lexed = Lexer.lex(SourceFile(path: input.path, bytes: input.bytes))
        switch vector.outcome {
        case let .refused(code, file, span, pointer, candidates):
            let error = try #require(lexed.stop?.error, "\(vector.id) gives no lexical error")
            #expect(error.code.description == code)
            #expect(error.file == file)
            #expect(written(error.location) == (span?.description ?? pointer.map { "#\($0)" } ?? "the whole file"))
            #expect(error.candidates == candidates)
        case let .accepted(expected):
            #expect(lexed.diagnostics.isEmpty, "\(lexed.diagnostics.map(\.message))")
            let listing = try String(contentsOf: ConformanceVectors.folder.appending(path: expected), encoding: .utf8)
            #expect(lexed.tokenListing == listing)
        }
    }

    private func written(_ location: Diagnostic.Location?) -> String {
        switch location {
        case let .span(span)?: "\(span.start)..<\(span.end) at \(span.line):\(span.column)"
        case let .pointer(pointer)?: "#\(pointer)"
        case nil: "the whole file"
        }
    }
}
