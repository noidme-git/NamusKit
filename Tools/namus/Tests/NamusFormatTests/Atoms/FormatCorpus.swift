import Foundation
import NamusSyntax

/// The parts of the 1.0 draft the formatter's tests read from the repository: the format vectors of the conformance
/// corpus (spec 12.1.2) and the examples of chapter 6.
enum FormatCorpus {
    /// A format vector, as `vectors/vectors.json` gives it.
    struct Vector: Sendable, CustomStringConvertible {
        /// What the vector expects.
        enum Outcome: Sendable {
            /// `namus fmt --check` refuses the input with this code, in this file, at this span: start, end, line
            /// and column.
            case refused(code: String, file: String, span: [Int])
            /// The input prints as the file at this path from the `vectors` folder.
            case formatted(expected: String)
        }

        /// The vector's name.
        let id: String
        /// The input, a source file or a folder that holds one.
        let input: URL
        /// What the formatter must give.
        let outcome: Outcome

        var description: String { id }

        /// The input's source file, with the path a diagnostic names: the file, or a folder's one `.nms` file.
        func sourceFile() throws -> SourceFile {
            var isFolder: ObjCBool = false
            guard FileManager.default.fileExists(atPath: input.path, isDirectory: &isFolder) else {
                throw Problem(description: "\(id): no input at \(input.path)")
            }
            guard isFolder.boolValue else {
                return SourceFile(path: input.lastPathComponent, bytes: Array(try Data(contentsOf: input)))
            }
            let names = try FileManager.default.contentsOfDirectory(atPath: input.path).filter { $0.hasSuffix(".nms") }
            guard names.count == 1, let name = names.first else {
                throw Problem(description: "\(id): \(names.count) source files in \(input.path)")
            }
            return SourceFile(path: name, bytes: Array(try Data(contentsOf: input.appending(path: name))))
        }
    }

    /// A corpus the tests can't read as the spec lays it out.
    struct Problem: Error, CustomStringConvertible {
        let description: String
    }

    /// The folder of the 1.0 draft: this file is `Tools/namus/Tests/NamusFormatTests/Atoms/FormatCorpus.swift`.
    static let folder: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        return url.appending(path: "docs/namus/1.0")
    }()

    /// The format vectors, in the manifest's order; none when the manifest can't be read, which
    /// ``loadVectors()`` names.
    static var vectors: [Vector] { (try? loadVectors()) ?? [] }

    /// The format vectors, or the first problem reading them.
    static func loadVectors() throws -> [Vector] {
        let vectors = folder.appending(path: "vectors")
        let data = try Data(contentsOf: vectors.appending(path: "vectors.json"))
        let manifest = try JSONDecoder().decode(Manifest.self, from: data)
        return try manifest.vectors.filter { $0.kind == "format" }.map { entry in
            let expect = entry.expect
            let outcome: Vector.Outcome
            if let formatted = expect.formatted, expect.outcome == "accepted" {
                outcome = .formatted(expected: formatted)
            } else if expect.outcome == "refused", let code = expect.code, let file = expect.file,
                      let span = expect.span {
                outcome = .refused(code: code, file: file, span: [span.start, span.end, span.line, span.column])
            } else {
                throw Problem(description: "\(entry.id): an outcome the formatter's tests don't read")
            }
            return Vector(id: entry.id, input: vectors.appending(path: entry.input), outcome: outcome)
        }
    }

    /// The `.nms` files under the folder `name` of the 1.0 draft that read with no lexical or syntax error, each with
    /// its path from that folder, in the order of their paths.
    static func cleanSourceFiles(under name: String) -> [SourceFile] {
        let root = folder.appending(path: name)
        guard let paths = FileManager.default.enumerator(atPath: root.path) else { return [] }
        return paths.compactMap { $0 as? String }.filter { $0.hasSuffix(".nms") }.sorted().compactMap { path in
            guard let data = try? Data(contentsOf: root.appending(path: path)) else { return nil }
            let file = SourceFile(path: name + "/" + path, bytes: Array(data))
            return Parser.parse(file).firstError == nil ? file : nil
        }
    }

    /// The bytes of a file of the `vectors` folder.
    static func vectorFile(_ path: String) throws -> [UInt8] {
        Array(try Data(contentsOf: folder.appending(path: "vectors").appending(path: path)))
    }

    /// The modifiers a runtime applies around a view, in the order 6.6 lists them: each name in backticks from the
    /// start of the sentence that lists them up to `fallback`, which comes after them.
    static func appliedModifiers() throws -> [String] {
        let text = try String(contentsOf: folder.appending(path: "SPEC.md"), encoding: .utf8)
        guard let list = text.range(of: "Modifiers are printed in the order a runtime applies them"),
              let after = text.range(of: "Then come `fallback`", range: list.upperBound..<text.endIndex) else {
            return []
        }
        return text[list.upperBound..<after.lowerBound].split(separator: "`", omittingEmptySubsequences: false)
            .enumerated().compactMap { $0.offset.isMultiple(of: 2) ? nil : String($0.element) }
    }

    /// The fenced code blocks of the spec's section whose heading ends with `heading`, each with a final line feed.
    static func codeBlocks(in heading: String) throws -> [String] {
        let text = try String(contentsOf: folder.appending(path: "SPEC.md"), encoding: .utf8)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("#") && $0.hasSuffix(heading) }) else { return [] }
        var blocks: [String] = []
        var current: [Substring]?
        for line in lines[(start + 1)...] {
            if line.hasPrefix("#") { break }
            if line.hasPrefix("```") {
                if let block = current { blocks.append(block.map { $0 + "\n" }.joined()) }
                current = current == nil ? [] : nil
            } else {
                current?.append(line)
            }
        }
        return blocks
    }

    private struct Manifest: Decodable {
        let vectors: [Entry]
    }

    private struct Entry: Decodable {
        let id: String
        let kind: String
        let input: String
        let expect: Expect
    }

    private struct Expect: Decodable {
        struct Span: Decodable {
            let start: Int
            let end: Int
            let line: Int
            let column: Int
        }

        let outcome: String
        let code: String?
        let file: String?
        let span: Span?
        let formatted: String?
    }
}
