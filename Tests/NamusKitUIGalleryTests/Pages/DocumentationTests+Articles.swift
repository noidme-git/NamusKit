import Foundation
import NamusKitUITesting
import Testing

/// Two of the catalogue's articles are tables an app looks a component up in: Logging gives the category each one
/// writes under, and Customising one component gives each one's tokens type. Both are read against the code at every
/// level, so no component merges without its rows.
extension DocumentationTests {
    /// The text of the catalogue's article `name`, such as "Logging.md".
    static func article(_ name: String) throws -> String {
        let articles = try KitSources.files(withExtension: "md").filter { $0.path.hasSuffix(".docc/\(name)") }
        return try #require(articles.first, "\(name) is one of the catalogue's articles").text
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
    /// against the categories the code declares. Then the action bar, the chip group and the filter token did, while
    /// only the atoms' and the molecules' categories were read.
    @Test("Every log category the kit declares, at every level, has a row in the Logging article")
    func everyCategoryHasALoggingRow() throws {
        let declared = try KitSources.declaredCategories()
        try #require(
            declared.isSuperset(of: ["ui.theme", "ui.chip", "ui.action-bar", "ui.list-template", "ui.page"]),
            "every level's categories are read"
        )
        let rows = try Self.categoriesWithRows()
        try #require(rows.contains("ui.theme"), "the table's rows are read")
        let missing = declared.subtracting(rows)
        #expect(missing.isEmpty, "\(missing.sorted())")
    }

    /// A tokens type's documentation is how an app finds the components it styles, and the article's row names them
    /// too: this check holds every tokens type to naming them.
    @Test("Every tokens type names the components it styles, in the sentence ending \"with them\"")
    func everyTokensTypeNamesItsComponents() throws {
        let tokens = try Self.tokensTypes()
        try #require(tokens["ChipTokens"] == ["Chip", "ChipToggleStyle"], "the tokens types' sentences are read")
        let unnamed = tokens.filter { $0.value.isEmpty }.keys.sorted()
        #expect(unnamed.isEmpty, "name the components each styles, in a sentence ending \"with them\": \(unnamed)")
    }

    /// Seventeen tokens types of atoms and molecules merged without their rows, though the article says each component
    /// with tokens has one: nothing read the table against the code. Then 86 organisms' and a modifier's did, while
    /// only the atoms' and the molecules' components were read.
    @Test("Every tokens type, of a component at any level, has a row in the Customising one component article")
    func everyTokensTypeHasACustomisingRow() throws {
        let tokens = try Self.tokensTypes()
        try #require(tokens["ChipTokens"] == ["Chip", "ChipToggleStyle"], "two components in one sentence are read")
        try #require(tokens["AvatarEditableTokens"] == ["Avatar"], "a sentence over two lines is read")
        try #require(tokens["ActionBarTokens"] == ["ActionBar"], "an organism's tokens are read")
        let rows = try Self.tokensWithRows()
        try #require(rows.contains("ChipTokens"), "the table's rows are read")
        let missing = Set(tokens.keys).subtracting(rows)
        #expect(missing.isEmpty, "\(missing.sorted())")
    }
}
