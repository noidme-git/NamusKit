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

    /// The `check` vectors whose first diagnostic is a value check the lexer makes. A checker reports more, but
    /// in these one-file projects the lexer's first value check must already be the expected one.
    static let valueCheckVectors = ConformanceVectors.ofKind("check").filter { vector in
        guard case let .refused(code, _, _, _, _) = vector.outcome else { return false }
        return [DiagnosticCode.notNormalized, .nameTooLong, .numberOutOfRange].map(\.description).contains(code)
    }

    @Test func theCorpusHasValueCheckVectors() {
        #expect(Self.valueCheckVectors.count >= 3)
    }

    @Test(arguments: valueCheckVectors)
    func valueCheckVector(_ vector: ConformanceVector) throws {
        guard case let .refused(code, file, span, _, _) = vector.outcome else { return }
        let input = try vector.soleSourceFile()
        let lexed = Lexer.lex(SourceFile(path: input.path, bytes: input.bytes))
        #expect(lexed.stop == nil)
        let first = try #require(lexed.valueChecks.first, "\(vector.id) gives no value check")
        #expect(first.code.description == code)
        #expect(first.file == file)
        #expect(written(first.location) == (span?.description ?? "the whole file"))
    }

    private func written(_ location: Diagnostic.Location?) -> String {
        switch location {
        case let .span(span)?: "\(span.start)..<\(span.end) at \(span.line):\(span.column)"
        case let .pointer(pointer)?: "#\(pointer)"
        case nil: "the whole file"
        }
    }
}
