import Foundation
import Testing

/// The translators' comments: Xcode's string extraction rewrites a catalogue comment that differs from the one in the
/// source, so the note that tells translators they may reorder a word's numbers lived only in the catalogue, one
/// extraction from being lost. Every kit with a catalogue of its own is checked against its own code: only
/// NamusKitUI's was, so two of NamusKitPlacesUI's comments differed from its code through four rounds of words.
struct StringCommentTests {
    /// A word the kit's code declares as a `LocalizedStringResource` or a `Text`: the file it's in, its key as written,
    /// with any interpolations, and its comment as the compiler reads it.
    struct Declaration {
        let file: String
        let key: String
        let comment: String
    }

    /// The package's root, four folders up from this file.
    static let packageRoot = URL(filePath: #filePath)
        .deletingLastPathComponent() // Atoms
        .deletingLastPathComponent() // NamusKitUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()

    /// The kits with a String Catalog of their own, by their folder under Sources.
    static let kits: [String] = {
        let sources = packageRoot.appending(path: "Sources")
        let folders = (try? FileManager.default.contentsOfDirectory(atPath: sources.path())) ?? []
        return folders.filter { folder in
            FileManager.default.fileExists(
                atPath: sources.appending(path: "\(folder)/Resources/Localizable.xcstrings").path()
            )
        }.sorted()
    }()

    @Test("Every kit with a catalogue of its own is checked, NamusKitUI's among them")
    func everyCatalogueIsChecked() {
        #expect(Self.kits.contains("NamusKitUI"))
    }

    @Test(
        "Each word a kit's code declares has its catalogue's comment, so extracting the strings changes none",
        arguments: kits
    )
    func sourceCommentsAreTheCatalogues(kit: String) throws {
        let folder = Self.packageRoot.appending(path: "Sources/\(kit)")
        let catalogURL = folder.appending(path: "Resources/Localizable.xcstrings")
        let catalog = try JSONDecoder().decode(StringCatalog.self, from: Data(contentsOf: catalogURL))
        let declarations = try Self.declarations(in: folder)
        // Most of a kit's words are declared this way; a pattern that stopped finding them would pass vacuously.
        #expect(declarations.count * 2 > catalog.strings.count, "\(kit) declares \(declarations.count) words")
        for declaration in declarations {
            // The source doesn't say whether an interpolation is a number or a string, so a key such as
            // "\(position) of \(total)" can name "%lld of %lld" and another word's "%@ of %@": the word it declares
            // is the one with its comment, and exactly one may have it.
            let keys = catalog.strings.keys.filter { Self.key(declaration.key, names: $0) }
            #expect(!keys.isEmpty, "\(declaration.key) in \(kit)/\(declaration.file) names no catalogue word")
            let declared = keys.filter { catalog.strings[$0]?.comment == declaration.comment }
            #expect(
                declared.count == 1,
                """
                \(declaration.key) in \(kit)/\(declaration.file) names \(declared.count) catalogue words with the \
                comment "\(declaration.comment)"
                """
            )
        }
    }

    @Test("A key with interpolations names the catalogue word with a placeholder in each")
    func interpolatedKeys() {
        #expect(Self.key(#"\(position) of \(total)"#, names: "%lld of %lld"))
        #expect(Self.key(#"Original price \(format(price, style: style(for: price)))"#, names: "Original price %@"))
        #expect(!Self.key(#"\(count) in common"#, names: "In common"))
        // The source can't tell a number from a string, so the comment picks between such words.
        #expect(Self.key(#"\(position) of \(total)"#, names: "%@ of %@"))
        #expect(Self.key("Hidden", names: "Hidden"))
    }

    /// Every `LocalizedStringResource` and `Text` declared with a bundle and a comment in the Swift files under
    /// `folder`. Both are extracted alike, so a word one view declares as a `Text` and another as a resource, each
    /// with its own comment, would have the two merged in the catalogue.
    static func declarations(in folder: URL) throws -> [Declaration] {
        let quoted = #""((?:[^"\\]|\\.)*)""#
        let pattern = #"\b(?:LocalizedStringResource|Text)\(\s*"# + quoted
            + #",\s*(?:defaultValue:\s*"(?:[^"\\]|\\.)*",\s*)?"#
            + #"bundle:\s*#bundle,\s*comment:\s*(?:"""\n(.*?)\n\s*"""|"# + quoted + ")"
        let expression = try NSRegularExpression(pattern: pattern, options: .dotMatchesLineSeparators)
        let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }
            .filter { $0.pathExtension == "swift" } ?? []
        return try files.flatMap { file in
            let text = try String(contentsOf: file, encoding: .utf8)
            let range = NSRange(text.startIndex..., in: text)
            return expression.matches(in: text, range: range).compactMap { match -> Declaration? in
                func group(_ index: Int) -> String? {
                    Range(match.range(at: index), in: text).map { String(text[$0]) }
                }
                guard let key = group(1) else { return nil }
                let comment = group(2).map(joinedLines) ?? group(3)?.replacing("\\\"", with: "\"") ?? ""
                return Declaration(file: file.lastPathComponent, key: key, comment: comment)
            }
        }
    }

    /// A multi-line string literal's lines as the compiler joins them: each line's indentation dropped, and a line
    /// that ends in a backslash run on into the next.
    static func joinedLines(_ body: String) -> String {
        body.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .map { $0.hasSuffix("\\") ? String($0.dropLast()) : $0 + "\n" }
            .joined()
            .trimmingCharacters(in: .newlines)
    }

    /// Whether `key`, as the code writes it, names the catalogue word `word`: its text the same, with a number or a
    /// string placeholder where the code interpolates.
    static func key(_ key: String, names word: String) -> Bool {
        var pattern = ""
        var remaining = Substring(key)
        while let start = remaining.range(of: #"\("#) {
            pattern += NSRegularExpression.escapedPattern(for: String(remaining[..<start.lowerBound])) + "%(?:lld|@)"
            var depth = 1
            var index = start.upperBound
            while index < remaining.endIndex, depth > 0 {
                if remaining[index] == "(" { depth += 1 }
                if remaining[index] == ")" { depth -= 1 }
                index = remaining.index(after: index)
            }
            remaining = remaining[index...]
        }
        pattern += NSRegularExpression.escapedPattern(for: String(remaining))
        guard let expression = try? Regex(pattern) else { return false }
        return word.wholeMatch(of: expression) != nil
    }
}
