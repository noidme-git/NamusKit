import Foundation
import Testing

/// The kit's DocC catalogue lists every public type once, under its level, so none goes undocumented and none is
/// curated in two places; and every public view, style, shape and modifier says what it's made of and where it's
/// used, so a reader can follow a component down to its atoms and up to the screens that use it.
struct DocumentationTests {
    /// The kit's sources, four folders up from this file.
    static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent() // Pages
        .deletingLastPathComponent() // NamusKitUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()
        .appending(path: "Sources/NamusKitUI")

    /// The names of the public types declared at the top level of the kit's Swift files.
    static func publicTypes() throws -> [String] {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return try files(withExtension: "swift").flatMap { text in
            text.matches(of: declaration).map { String($0.output.1) }
        }
    }

    /// The type names the catalogue's pages list in their topics, as "- ``Name``", once for each time they're listed.
    static func listedTypes() throws -> [String] {
        let entry = /^- ``(\w+)``$/.anchorsMatchLineEndings()
        return try files(withExtension: "md").flatMap { text in
            text.matches(of: entry).map { String($0.output.1) }
        }
    }

    /// A public view, style, shape or modifier, and the doc comment above its declaration.
    struct Component {
        /// Its name: a type's, or a modifier's, whose overloads share it.
        let name: String
        /// The doc comment's lines, with the attributes between them and the declaration.
        let documentation: String

        /// Whether the doc comment says what it's made of and where it's used.
        var hasLineage: Bool {
            documentation.contains("/// - Made of: ") && documentation.contains("/// - Used by: ")
        }
    }

    /// The kit's public views, styles and shapes, declared at the top level of a file, and its modifiers: the public
    /// methods that return `some View`, other than a style's or a modifier's body.
    static func components() throws -> [Component] {
        try files(withExtension: "swift").flatMap { text in
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return lines.indices.compactMap { index -> Component? in
                guard lines[index].hasPrefix("public ") || lines[index].hasPrefix("    public func ") else {
                    return nil
                }
                let end = lines[index...].firstIndex { $0.contains("{") } ?? index
                guard let name = componentName(declaredBy: lines[index...end].joined(separator: " ")) else {
                    return nil
                }
                let above = lines[..<index].reversed().prefix { line in
                    let trimmed = line.trimmingCharacters(in: .whitespaces)
                    return trimmed.hasPrefix("///") || trimmed.hasPrefix("@")
                }
                return Component(name: name, documentation: above.reversed().joined(separator: "\n"))
            }
        }
    }

    /// The protocols that make a type a component: views, the shapes they draw and the styles of system controls.
    static let componentProtocols: Set<String> = [
        "View", "ViewModifier", "Shape", "InsettableShape",
        "ButtonStyle", "PrimitiveButtonStyle", "LabelStyle", "ToggleStyle", "GaugeStyle"
    ]

    /// The name a declaration starting at its first line gives a component, or nil when it declares something else.
    static func componentName(declaredBy declaration: String) -> String? {
        let type = /^public (?:final )?struct (\w+)(?:<[^>]*>)?:([^{]*)/
        let modifier = /^    public func (\w+)[^{]*-> some View/
        if let match = declaration.firstMatch(of: type) {
            let conformances = match.output.2.split { !$0.isLetter }.map(String.init)
            return componentProtocols.isDisjoint(with: conformances) ? nil : String(match.output.1)
        }
        if let match = declaration.firstMatch(of: modifier), !["body", "makeBody"].contains(match.output.1) {
            return String(match.output.1)
        }
        return nil
    }

    /// The text of every file under the kit's sources with `pathExtension`.
    static func files(withExtension pathExtension: String) throws -> [String] {
        var texts: [String] = []
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == pathExtension else { continue }
            texts.append(try String(contentsOf: file, encoding: .utf8))
        }
        return texts
    }

    @Test("Every public type is listed in the catalogue's topics, and only once")
    func everyTypeOnce() throws {
        let listed = try Self.listedTypes()
        #expect(Set(try Self.publicTypes()) == Set(listed))
        let repeated = Dictionary(grouping: listed, by: { $0 }).filter { $0.value.count > 1 }.keys
        #expect(repeated.isEmpty, "\(repeated.sorted())")
    }

    /// Ten components merged without it, among them every conversation atom: nothing checked that they had it.
    @Test("Every public view, style, shape and modifier says what it's made of and where it's used")
    func everyComponentHasLineage() throws {
        let components = try Self.components()
        #expect(components.contains { $0.name == "Banner" })
        #expect(components.contains { $0.name == "BubbleShape" })
        #expect(components.contains { $0.name == "watermark" })
        let overloads = Dictionary(grouping: components, by: \.name)
        let missing = overloads.filter { _, declarations in !declarations.contains(where: \.hasLineage) }.keys
        #expect(missing.isEmpty, "\(missing.sorted())")
    }
}
