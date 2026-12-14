import Foundation
import Testing

/// One vector of the conformance corpus (spec 12.1), as the manifest `vectors/vectors.json` gives it.
struct ConformanceVector: Sendable, CustomTestStringConvertible {
    /// A span of 7.2, as the manifest writes it.
    struct Span: Decodable, Hashable, Sendable, CustomStringConvertible {
        let start: Int
        let end: Int
        let line: Int
        let column: Int

        var description: String { "\(start)..<\(end) at \(line):\(column)" }
    }

    /// The outcome the vector expects.
    enum Outcome: Sendable {
        /// The input is refused with this first diagnostic. A diagnostic about a whole file has no span, and one
        /// in a JSON file has a pointer in its place.
        case refused(code: String, file: String, span: Span?, pointer: String?, candidates: [String])
        /// The input is accepted, and gives the expected file at this path from the `vectors` folder.
        case accepted(expected: String)
    }

    /// The vector's name, unique in the corpus.
    let id: String
    /// `lex`, `parse`, `format`, `lower` or `check`.
    let kind: String
    /// The input: a source file, or a folder, from the `vectors` folder.
    let input: URL
    /// What an implementation must give.
    let outcome: Outcome

    var testDescription: String { id }

    /// The input's one source file, with the path a diagnostic gives for it: a folder's single `.nms` file, or
    /// the file the input names, each read alone (12.1.1).
    func soleSourceFile() throws -> (path: String, bytes: [UInt8]) {
        var isFolder: ObjCBool = false
        guard FileManager.default.fileExists(atPath: input.path, isDirectory: &isFolder) else {
            throw ConformanceVectors.Problem(description: "\(id): no input at \(input.path)")
        }
        guard isFolder.boolValue else { return (input.lastPathComponent, Array(try Data(contentsOf: input))) }
        let names = try FileManager.default.contentsOfDirectory(atPath: input.path).filter { $0.hasSuffix(".nms") }
        guard names.count == 1, let name = names.first else {
            throw ConformanceVectors.Problem(description: "\(id): \(names.count) source files in \(input.path)")
        }
        return (name, Array(try Data(contentsOf: input.appending(path: name))))
    }
}

/// The conformance corpus of the 1.0 draft, read from the repository.
enum ConformanceVectors {
    /// A manifest the harness can't read as the spec lays it out.
    struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    private struct Manifest: Decodable {
        let languageVersion: String
        let vectors: [Entry]
    }

    private struct Entry: Decodable {
        let id: String
        let kind: String
        let input: String
        let expect: Expect
    }

    private struct Expect: Decodable {
        let outcome: String
        let code: String?
        let file: String?
        let span: ConformanceVector.Span?
        let pointer: String?
        let candidates: [String]?
        let tokens: String?
        let outline: String?
        let formatted: String?
    }

    /// The `vectors` folder.
    static let folder = Specification.folder.appending(path: "vectors")

    /// Every vector of the manifest, or a problem with the first one the harness can't read.
    static func load() throws -> [ConformanceVector] {
        let data = try Data(contentsOf: folder.appending(path: "vectors.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        guard manifest.languageVersion == "1.0" else {
            throw Problem(description: "The corpus is for language \(manifest.languageVersion)")
        }
        return try manifest.vectors.map(vector)
    }

    /// The vectors of one kind, for a parameterized test. A manifest that can't be read gives none here, and
    /// ``load()`` names the problem in the test that reads it.
    static func ofKind(_ kind: String) -> [ConformanceVector] {
        ((try? load()) ?? []).filter { $0.kind == kind }
    }

    private static func vector(_ entry: Entry) throws -> ConformanceVector {
        let expect = entry.expect
        let outcome: ConformanceVector.Outcome
        switch expect.outcome {
        case "refused":
            guard let code = expect.code else { throw Problem(description: "\(entry.id): a refusal with no code") }
            outcome = .refused(code: code, file: expect.file ?? "", span: expect.span, pointer: expect.pointer,
                               candidates: expect.candidates ?? [])
        case "accepted":
            outcome = .accepted(expected: expect.tokens ?? expect.outline ?? expect.formatted ?? "")
        default:
            throw Problem(description: "\(entry.id): the outcome \(expect.outcome)")
        }
        return ConformanceVector(id: entry.id, kind: entry.kind, input: folder.appending(path: entry.input),
                                 outcome: outcome)
    }
}
