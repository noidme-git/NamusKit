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

    /// Every fenced code block of the draft, in order, each with the first line after it that isn't empty: for a
    /// counter-example, the line that names its code, such as `N1032 at line 2, column 1.`
    static func codeBlocksWithTheLineAfter() throws -> [(text: String, lineAfter: String)] {
        let lines = try text().split(separator: "\n", omittingEmptySubsequences: false)
        var blocks: [(text: String, lineAfter: String)] = []
        var opening: Int?
        for (index, line) in lines.enumerated() where line.hasPrefix("```") {
            guard let start = opening else {
                opening = index
                continue
            }
            opening = nil
            let after = lines[(index + 1)...].first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
            blocks.append((lines[(start + 1)..<index].joined(separator: "\n"), String(after)))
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
