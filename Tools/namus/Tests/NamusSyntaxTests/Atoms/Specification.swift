import Foundation

/// The language's 1.0 draft, read from the repository, so tests check the code against the spec's own text.
enum Specification {
    /// The repository's root folder: this file is `Tools/namus/Tests/NamusSyntaxTests/Atoms/Specification.swift`.
    static let repository: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<6 { url.deleteLastPathComponent() }
        return url
    }()

    /// The folder of the 1.0 draft.
    static let folder = repository.appending(path: "docs/namus/1.0")

    /// The draft's text.
    static func text() throws -> String {
        try String(contentsOf: folder.appending(path: "SPEC.md"), encoding: .utf8)
    }

    /// The lines of the section whose heading is `heading`, up to the next heading of any level.
    static func section(_ heading: String) throws -> [Substring] {
        let lines = try text().split(separator: "\n", omittingEmptySubsequences: false)
        guard let start = lines.firstIndex(where: { $0.hasPrefix("#") && $0.hasSuffix(heading) }) else { return [] }
        let rest = lines[(start + 1)...]
        let end = rest.firstIndex { $0.hasPrefix("#") } ?? rest.endIndex
        return Array(rest[..<end])
    }

    /// The fenced code blocks of the section whose heading is `heading`, each as its text.
    static func codeBlocks(in heading: String) throws -> [String] {
        var blocks: [String] = []
        var current: [Substring]?
        for line in try section(heading) {
            if line.hasPrefix("```") {
                if let block = current {
                    blocks.append(block.joined(separator: "\n"))
                    current = nil
                } else {
                    current = []
                }
            } else {
                current?.append(line)
            }
        }
        return blocks
    }

    /// The fenced code blocks of the section whose heading is `heading` that the text calls examples: those whose
    /// last line of text before them starts with `Example`, each as its text.
    static func examples(in heading: String) throws -> [String] {
        var blocks: [String] = []
        var current: [Substring]?
        var isExample = false
        var lastText: Substring = ""
        for line in try section(heading) {
            if line.hasPrefix("```") {
                if let block = current {
                    if isExample { blocks.append(block.joined(separator: "\n")) }
                    current = nil
                } else {
                    current = []
                    isExample = lastText.hasPrefix("Example")
                }
            } else if current != nil {
                current?.append(line)
            } else if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                lastText = line
            }
        }
        return blocks
    }

    /// The paragraphs of the section whose heading is `heading`, each with its wrapped lines joined by a space.
    static func paragraphs(in heading: String) throws -> [String] {
        try section(heading)
            .split { $0.trimmingCharacters(in: .whitespaces).isEmpty }
            .map { $0.joined(separator: " ") }
    }

    /// The words written in backticks in `text`.
    static func backtickedWords(in text: some StringProtocol) -> [String] {
        text.split(separator: "`", omittingEmptySubsequences: false).enumerated()
            .filter { $0.offset % 2 == 1 }
            .map { String($0.element) }
    }
}
