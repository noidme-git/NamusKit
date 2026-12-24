import Foundation
import NamusKitUITesting
import Testing

/// The kit's DocC catalogue lists every public type once, under its level, so none goes undocumented and none is
/// curated in two places; and every public view, style, shape and modifier says what it's made of and where it's
/// used, so a reader can follow a component down to its atoms and up to the screens that use it.
struct DocumentationTests {
    /// The names of the public types declared at the top level of the kit's Swift files.
    static func publicTypes() throws -> [String] {
        try KitSources.files(withExtension: "swift").flatMap { KitSources.publicTypes(in: $0.text) }
    }

    /// The type names the catalogue's pages list in their topics, as "- ``Name``", once for each time they're listed.
    static func listedTypes() throws -> [String] {
        let entry = /^- ``(\w+)``$/.anchorsMatchLineEndings()
        return try KitSources.files(withExtension: "md").flatMap { file in
            file.text.matches(of: entry).map { String($0.output.1) }
        }
    }

    /// A public view, style, shape or modifier, or an internal part of the kit, and the doc comment above its
    /// declaration.
    struct Component {
        /// Its name: a type's, or a modifier's, whose overloads share it.
        let name: String
        /// The doc comment's lines, with the attributes between them and the declaration.
        let documentation: String
        /// The file it's declared in, under the kit's sources, such as "Atoms/Icon.swift".
        let path: String

        /// Whether the doc comment says what it's made of and where it's used.
        var hasLineage: Bool {
            documentation.contains("/// - Made of: ") && documentation.contains("/// - Used by: ")
        }

        /// The words of the doc comment's "Used by" line, with the lines it runs on to; none without one.
        var usedBy: Set<String> {
            var paragraph: [String] = []
            for line in documentation.split(separator: "\n").map({ $0.trimmingCharacters(in: .whitespaces) }) {
                if line.hasPrefix("/// - Used by: ") {
                    paragraph = [line]
                } else if !paragraph.isEmpty, line.hasPrefix("///   ") {
                    paragraph.append(line)
                } else if !paragraph.isEmpty {
                    break
                }
            }
            return KitSources.words(in: paragraph.joined(separator: " "))
        }
    }

    /// The kit's public views, styles and shapes, declared at the top level of a file, and its modifiers: the public
    /// methods that return `some View`, other than a style's or a modifier's body.
    static func components() throws -> [Component] {
        try KitSources.files(withExtension: "swift").flatMap { file in
            let lines = file.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return lines.indices.compactMap { index -> Component? in
                guard lines[index].hasPrefix("public ") || lines[index].hasPrefix("    public func ") else {
                    return nil
                }
                let end = lines[index...].firstIndex { $0.contains("{") } ?? index
                guard let name = componentName(declaredBy: lines[index...end].joined(separator: " ")) else {
                    return nil
                }
                return Component(name: name, documentation: documentation(above: index, in: lines), path: file.path)
            }
        }
    }

    /// The kit's internal types and modifiers whose doc comment has a "Used by" line: parts kept inside the kit, each
    /// line held to the code as a public component's is. A part with no such line isn't read.
    static func internalParts() throws -> [Component] {
        try KitSources.files(withExtension: "swift").flatMap { file in
            let lines = file.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            return lines.indices.compactMap { index -> Component? in
                guard let name = internalPartName(declaredBy: lines[index]) else { return nil }
                let part = Component(name: name, documentation: documentation(above: index, in: lines), path: file.path)
                return part.documentation.contains("/// - Used by: ") ? part : nil
            }
        }
    }

    /// The name the first line of an internal declaration gives it: a type's, declared at the top level of a file
    /// with no access level or at package access, which the gallery reaches and no app sees, or a method's, declared
    /// in an extension; nil for anything else.
    static func internalPartName(declaredBy line: String) -> String? {
        if let match = line.firstMatch(of: /^(?:package )?(?:final )?(?:struct|enum|class|actor) (\w+)/) {
            return String(match.output.1)
        }
        if let match = line.firstMatch(of: /^    (?:package )?func (\w+)/) {
            return String(match.output.1)
        }
        return nil
    }

    /// The doc comment above the declaration that starts at `lines[index]`, with the attributes between them.
    static func documentation(above index: Int, in lines: [String]) -> String {
        let above = lines[..<index].reversed().prefix { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            return trimmed.hasPrefix("///") || trimmed.hasPrefix("@")
        }
        return above.reversed().joined(separator: "\n")
    }

    /// The protocols that make a type a component: views, the shapes they draw and the styles of system controls.
    static let componentProtocols: Set<String> = [
        "View", "ViewModifier", "Shape", "InsettableShape",
        "DisclosureGroupStyle",
        "ButtonStyle", "PrimitiveButtonStyle", "LabelStyle", "ToggleStyle", "GaugeStyle", "ProgressViewStyle",
        "TipViewStyle"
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
