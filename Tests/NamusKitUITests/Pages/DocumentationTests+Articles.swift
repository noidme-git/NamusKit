import Foundation
import Testing

/// Two of the catalogue's articles are tables an app looks a component up in: Logging gives the category each one
/// writes under, and Customising one component gives each one's tokens type. Both are read against the code, so an
/// atom or a molecule never merges without its rows; the organisms join when `levelsWithRows` widens.
extension DocumentationTests {
    /// The levels whose components the two tables are checked against: the atoms and the molecules, for now. The
    /// organisms join once each of theirs has its rows.
    static let levelsWithRows: Set<String> = ["Atoms", "Molecules"]

    /// The kit's Swift files at `levels`: those whose path starts with one of the levels' folders.
    static func swiftFiles(at levels: Set<String>) throws -> [KitSources.File] {
        try KitSources.files(withExtension: "swift").filter { file in
            levels.contains(String(file.path.prefix { $0 != "/" }))
        }
    }

    /// The public types the kit's files at `levels` declare.
    static func publicTypes(at levels: Set<String>) throws -> Set<String> {
        Set(try swiftFiles(at: levels).flatMap { KitSources.publicTypes(in: $0.text) })
    }

    /// The text of the catalogue's article `name`, such as "Logging.md".
    static func article(_ name: String) throws -> String {
        let articles = try KitSources.files(withExtension: "md").filter { $0.path.hasSuffix(".docc/\(name)") }
        return try #require(articles.first, "\(name) is one of the catalogue's articles").text
    }

    /// The log categories the kit's files at `levels` declare, as `static let category = "ui.chip"`.
    static func declaredCategories(at levels: Set<String>) throws -> Set<String> {
        let declaration = /static let category = "([^"]+)"/
        return Set(try swiftFiles(at: levels).flatMap { file in
            file.text.matches(of: declaration).map { String($0.output.1) }
        })
    }

    /// The categories the Logging article's table has a row for: each row's first cell, as in "| `ui.chip` |".
    static func categoriesWithRows() throws -> Set<String> {
        let row = /^\| `([^`]+)` \|/.anchorsMatchLineEndings()
        return Set(try article("Logging.md").matches(of: row).map { String($0.output.1) })
    }

    /// The kit's tokens types, each with the kit's types its documentation names in the sentence that ends "with
    /// them", as in "``Chip`` and ``ChipToggleStyle`` draw with them": the components it styles, or none. A view
    /// modifier is named by its symbol, as
    /// ``SwiftUI/View/completionList(isPresented:items:edge:onChoose:row:)`` is, and counts where the kit declares it.
    static func tokensTypes() throws -> [String: [String]] {
        let files = try KitSources.files(withExtension: "swift")
        let kitTypes = Set(files.flatMap { KitSources.publicTypes(in: $0.text) })
        let kitFunctions = Set(files.flatMap { file in
            file.text.matches(of: /public func (\w+)/).map { String($0.output.1) }
        })
        var tokens: [String: [String]] = [:]
        for file in files {
            let lines = file.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            for index in lines.indices where lines[index].hasPrefix("public struct ") {
                guard let declaration = lines[index].firstMatch(of: /^public struct (\w+Tokens):/) else { continue }
                let above = lines[..<index].reversed().prefix { $0.hasPrefix("///") || $0.hasPrefix("@") }
                let documentation = above.reversed()
                    .filter { $0.hasPrefix("///") }
                    .map { $0.dropFirst(3).trimmingCharacters(in: .whitespaces) }
                    .joined(separator: " ")
                let sentence = documentation.firstMatch(of: /([^.]*) with them/)?.output.1 ?? ""
                let types = sentence.matches(of: /``(\w+)``/).map { String($0.output.1) }.filter(kitTypes.contains)
                let modifiers = sentence.matches(of: /``SwiftUI\/View\/(\w+)\(/)
                    .map { String($0.output.1) }
                    .filter(kitFunctions.contains)
                tokens[String(declaration.output.1)] = types + modifiers
            }
        }
        return tokens
    }

    /// The tokens types the Customising one component article's table has a row for: each row's second cell, as in
    /// "| ``Chip``, ``ChipToggleStyle`` | ``ChipTokens`` |".
    static func tokensWithRows() throws -> Set<String> {
        let row = /^\|[^|\n]*\| ``(\w+)`` \|/.anchorsMatchLineEndings()
        return Set(try article("CustomisingOneComponent.md").matches(of: row).map { String($0.output.1) })
    }

    /// The quantity stepper, the range slider and the sort menu merged without their rows: nothing read the table
    /// against the categories the code declares.
    @Test("Every log category an atom or a molecule declares has a row in the Logging article")
    func everyCategoryHasALoggingRow() throws {
        let declared = try Self.declaredCategories(at: Self.levelsWithRows)
        try #require(declared.isSuperset(of: ["ui.theme", "ui.chip"]), "an atom's and a molecule's categories are read")
        let rows = try Self.categoriesWithRows()
        try #require(rows.contains("ui.theme"), "the table's rows are read")
        let missing = declared.subtracting(rows)
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    /// The rows' check below finds a tokens type's level from the components its documentation names, so it can't see
    /// one that names none: this check holds the tokens types of every level to naming them.
    @Test("Every tokens type names the components it styles, in the sentence ending \"with them\"")
    func everyTokensTypeNamesItsComponents() throws {
        let tokens = try Self.tokensTypes()
        try #require(tokens["ChipTokens"] == ["Chip", "ChipToggleStyle"], "the tokens types' sentences are read")
        let unnamed = tokens.filter { $0.value.isEmpty }.keys.sorted()
        #expect(unnamed.isEmpty, "name the components each styles, in a sentence ending \"with them\": \(unnamed)")
    }

    /// Seventeen tokens types of atoms and molecules merged without their rows, though the article says each component
    /// with tokens has one: nothing read the table against the code.
    @Test("Every tokens type of an atom or a molecule has a row in the Customising one component article")
    func everyTokensTypeHasACustomisingRow() throws {
        let tokens = try Self.tokensTypes()
        try #require(tokens["ChipTokens"] == ["Chip", "ChipToggleStyle"], "two components in one sentence are read")
        try #require(tokens["AvatarEditableTokens"] == ["Avatar"], "a sentence over two lines is read")
        let components = try Self.publicTypes(at: Self.levelsWithRows)
        let checked = tokens.filter { $0.value.contains(where: components.contains) }
        let rows = try Self.tokensWithRows()
        try #require(rows.contains("ChipTokens"), "the table's rows are read")
        let missing = Set(checked.keys).subtracting(rows)
        #expect(missing.isEmpty, "\(missing.sorted())")
    }
}
