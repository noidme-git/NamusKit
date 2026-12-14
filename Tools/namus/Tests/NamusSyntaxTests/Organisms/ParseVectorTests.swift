import Foundation
import Testing
@testable import NamusSyntax

/// Every `parse` vector of the conformance corpus (spec 12.1.1): a refused one gives its first error, with the same
/// code, file and span; an accepted one reads with no error and gives exactly the bytes of its expected outline.
/// Each one's tree prints back the input's bytes.
struct ParseVectorTests {
    @Test func theCorpusHasRefusedAndAcceptedParseVectors() throws {
        let vectors = try ConformanceVectors.load().filter { $0.kind == "parse" }
        let refused = vectors.filter { if case .refused = $0.outcome { true } else { false } }
        #expect(refused.count > 0)
        #expect(refused.count < vectors.count)
        #expect(ConformanceVectors.ofKind("parse").count == vectors.count)
    }

    @Test(arguments: ConformanceVectors.ofKind("parse"))
    func parseVector(_ vector: ConformanceVector) throws {
        let input = try vector.soleSourceFile()
        let tree = Parser.parse(SourceFile(path: input.path, bytes: input.bytes))
        #expect(tree.printed == input.bytes)
        switch vector.outcome {
        case let .refused(code, file, span, pointer, candidates):
            let error = try #require(tree.firstError, "\(vector.id) gives no error")
            #expect(error.code.description == code)
            #expect(error.file == file)
            #expect(written(error.location) == (span?.description ?? pointer.map { "#\($0)" } ?? "the whole file"))
            #expect(error.candidates == candidates)
        case let .accepted(expected):
            #expect(tree.errors.isEmpty, "\(tree.errors.map(\.message))")
            let outline = try String(contentsOf: ConformanceVectors.folder.appending(path: expected), encoding: .utf8)
            #expect(tree.outline == outline)
        }
    }
}
