import Foundation
import NamusSyntax
import Testing
@testable import NamusCheck

/// A `check` vector of the conformance corpus whose class is `compiler` (spec 12.1.3): a project, and the first
/// diagnostic a compiler gives for it.
struct CheckVector: Sendable, CustomTestStringConvertible {
    /// The vector's name, unique in the corpus.
    let id: String
    /// The section whose rule the vector shows, such as `8.4.3`.
    let rule: String
    /// The project's files: the input's, and the corpus's that the input doesn't replace.
    let files: [ProjectFile]
    /// The first diagnostic, as ``written(_:withCandidates:)`` writes it.
    let expected: String
    /// Whether the vector names the first diagnostic's candidates, so they are compared too.
    let comparesCandidates: Bool
    /// The first diagnostic as the vector writes it in JSON.
    let expect: CheckVectors.Expect
    /// What the project is checked for: a release build when the vector's `build` is `release`, and otherwise a
    /// debug build (12.1.3).
    let build: Build

    var testDescription: String { id }

    /// What the checker gives for the project, written as ``expected`` is.
    func outcome() -> String {
        let checked = Checker.check(files, with: .conformance, for: build)
        return checked.firstError.map { written($0, withCandidates: comparesCandidates) } ?? "accepted"
    }
}

/// The project of a `lower` vector (spec 12.1.4): one a compiler accepts, and lowers.
struct AcceptedProject: Sendable, CustomTestStringConvertible {
    /// The vector's name.
    let id: String
    /// The project's files.
    let files: [ProjectFile]

    var testDescription: String { id }

    /// What the checker gives for the project, checked as a debug build as 12.1.3 puts it together: `accepted`, or
    /// its first diagnostic.
    func outcome() -> String {
        Checker.check(files, with: .conformance, for: .debug).firstError.map { written($0, withCandidates: false) }
            ?? "accepted"
    }
}

/// The compiler's check vectors of the 1.0 draft, read from the repository.
enum CheckVectors {
    /// The `vectors` folder: this file is `Tools/namus/Tests/NamusCheckTests/Atoms/CheckVectors.swift`.
    static let folder: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        return url.appending(path: "docs/namus/1.0/vectors")
    }()

    /// The files of the corpus project (12.2), by path.
    static let corpus: [String: [UInt8]] = (try? files(in: folder.appending(path: "corpus"))) ?? [:]

    /// Every check vector of the class `compiler`; none when the manifest can't be read, which
    /// ``CheckVectorTests`` reports.
    static let compiler: [CheckVector] = (try? load()) ?? []

    /// The project of every `lower` vector (spec 12.1.4), which a compiler accepts; none when the manifest can't be
    /// read.
    static let accepted: [AcceptedProject] = (try? loadAccepted()) ?? []

    private struct Manifest: Decodable {
        let vectors: [Entry]
    }

    private struct Entry: Decodable {
        let id: String
        let kind: String
        let classes: [String]
        let rule: String
        let input: String
        let corpus: Bool?
        let build: String?
        let expect: Expect
    }

    private struct LowerManifest: Decodable {
        let vectors: [LowerEntry]
    }

    private struct LowerEntry: Decodable {
        let id: String
        let kind: String
        let input: String
        let corpus: Bool?
    }

    /// Reads the project of every `lower` vector: its input's files, and the corpus's that the input doesn't replace.
    static func loadAccepted() throws -> [AcceptedProject] {
        let data = try Data(contentsOf: folder.appending(path: "vectors.json"))
        let entries = try JSONDecoder().decode(LowerManifest.self, from: data).vectors
        return try entries.filter { $0.kind == "lower" }.map { entry in
            var files = entry.corpus == true ? corpus : [:]
            files.merge(try Self.files(in: folder.appending(path: entry.input))) { $1 }
            return AcceptedProject(id: entry.id, files: files.map { ProjectFile(path: $0.key, bytes: $0.value) })
        }
    }

    /// A diagnostic in JSON, as a vector writes its expectation and `namus check --json` writes each diagnostic
    /// (7.10, 12.1.3), with the members the vector compares.
    struct Expect: Decodable, Equatable, Sendable {
        let code: String?
        let file: String?
        let span: Span?
        let pointer: String?
        let candidates: [String]?

        /// Whether `other`, a diagnostic the tool wrote, is this one: its code, its file, its span or pointer, and
        /// its candidates when this one names them.
        func isMet(by other: Expect) -> Bool {
            code == other.code && file == other.file && span == other.span && pointer == other.pointer
                && (candidates == nil || candidates == (other.candidates ?? []))
        }
    }

    /// A span in JSON.
    struct Span: Decodable, Equatable, Sendable {
        let start: Int
        let end: Int
        let line: Int
        let column: Int
    }

    /// What `namus check --json` writes.
    struct Output: Decodable {
        let diagnostics: [Expect]
    }

    /// Reads the manifest and every compiler check vector's files.
    static func load() throws -> [CheckVector] {
        let data = try Data(contentsOf: folder.appending(path: "vectors.json"))
        let entries = try JSONDecoder().decode(Manifest.self, from: data).vectors
        return try entries.filter { $0.kind == "check" && $0.classes == ["compiler"] }.map { entry in
            var files = entry.corpus == true ? corpus : [:]
            files.merge(try Self.files(in: folder.appending(path: entry.input))) { $1 }
            let expect = entry.expect
            let location = if let span = expect.span {
                "\(span.start)..<\(span.end) \(span.line):\(span.column)"
            } else if let pointer = expect.pointer {
                "#\(pointer)"
            } else {
                "the whole file"
            }
            let candidates = expect.candidates.map { " [" + $0.joined(separator: ", ") + "]" } ?? ""
            return CheckVector(
                id: entry.id, rule: entry.rule,
                files: files.map { ProjectFile(path: $0.key, bytes: $0.value) },
                expected: "\(expect.code ?? "?") \(expect.file ?? "?") \(location)\(candidates)",
                comparesCandidates: expect.candidates != nil, expect: expect,
                build: entry.build == "release" ? .release : .debug
            )
        }
    }

    /// Every file under `folder`, by its path from it.
    static func files(in folder: URL) throws -> [String: [UInt8]] {
        let base = folder.standardizedFileURL.path + "/"
        var files: [String: [UInt8]] = [:]
        let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: [.isRegularFileKey])
        while let url = walker?.nextObject() as? URL {
            guard try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else { continue }
            files[String(url.standardizedFileURL.path.dropFirst(base.count))] = Array(try Data(contentsOf: url))
        }
        return files
    }
}

/// A first diagnostic as a vector gives it: `N0407 Counter.nms 72..<77 5:13`, with the candidates in brackets
/// when `withCandidates`.
func written(_ diagnostic: Diagnostic, withCandidates: Bool) -> String {
    let location = switch diagnostic.location {
    case .span(let span)?: "\(span.start)..<\(span.end) \(span.line):\(span.column)"
    case .pointer(let pointer)?: "#\(pointer)"
    case nil: "the whole file"
    }
    let candidates = withCandidates ? " [" + diagnostic.candidates.joined(separator: ", ") + "]" : ""
    return "\(diagnostic.code) \(diagnostic.file) \(location)\(candidates)"
}
