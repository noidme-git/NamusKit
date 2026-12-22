import Foundation

/// The kit's sources, read as text: the one reader the documentation tests, the gallery's levels and the source checks
/// share, so all see the kit's files, its public types, its code and its words the same way. Tests at every level use
/// it, such as a molecule's check that it swaps its symbols through the theme, so it sits with the atoms.
enum KitSources {
    /// The kit's sources, `Sources/NamusKitUI`, four folders up from this file.
    static let root = URL(filePath: #filePath)
        .deletingLastPathComponent() // Atoms
        .deletingLastPathComponent() // NamusKitUITests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent()
        .appending(path: "Sources/NamusKitUI")

    /// A file of the kit's sources.
    struct File {
        /// Where it is under the sources' folder, such as "Atoms/Icon.swift".
        let path: String
        /// Its text.
        let text: String
    }

    /// Every file under `folder`, the sources' own by default, with `pathExtension`, by path; none when it has none.
    static func files(withExtension pathExtension: String, in folder: URL = root) throws -> [File] {
        let base = root.standardizedFileURL.pathComponents
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        var files: [File] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == pathExtension else { continue }
            let path = url.standardizedFileURL.pathComponents.dropFirst(base.count).joined(separator: "/")
            files.append(File(path: path, text: try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The log categories the kit's Swift files declare, at every level, as `static let category = "ui.chip"`; an empty
    /// one too, so a category left blank is still found.
    static func declaredCategories() throws -> Set<String> {
        let declaration = /static let category = "([^"]*)"/
        return Set(try files(withExtension: "swift").flatMap { file in
            file.text.matches(of: declaration).map { String($0.output.1) }
        })
    }

    /// The names of the public types declared at the top level of `text`.
    static func publicTypes(in text: String) -> [String] {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return text.matches(of: declaration).map { String($0.output.1) }
    }

    /// `text` with its string literals emptied, those over several lines first, and its comments left out, so a word
    /// shown or said is never taken for a type named.
    static func code(of text: String) -> String {
        text.replacing(/"""[\s\S]*?"""/, with: "\"\"")
            .replacing(/"(?:[^"\\\n]|\\.)*"/, with: "\"\"")
            .replacing(/\/\/[^\n]*/, with: "")
    }

    /// The identifiers in `text`.
    static func words(in text: String) -> Set<String> {
        Set(text.matches(of: /[A-Za-z_]\w*/).map { String($0.output) })
    }

    /// A shorthand an extension declares for a style: `primary` for ``PrimaryButtonStyle``, which a view writes as
    /// `.buttonStyle(.primary)`.
    struct StyleShorthand: Hashable {
        /// The modifier that takes the style: "buttonStyle".
        let modifier: String
        /// The shorthand: "primary".
        let shorthand: String
        /// The style's type: "PrimaryButtonStyle".
        let style: String
    }

    /// A public method a top-level type or extension declares: `photo(_:)` on ``Avatar``, which returns a
    /// ``DecoratedAvatar``, or `watermark(_:)` on `View`, a modifier any view takes.
    struct Method: Hashable {
        /// The type whose body or extension declares it: "Avatar", or "View" for a modifier on every view.
        let receiver: String
        /// Its name: "photo".
        let name: String
        /// The name of the type it returns: "DecoratedAvatar", or "View" for `some View`.
        let returns: String
    }

    /// The public methods `text` declares one level inside its top-level types and extensions, each with the type it
    /// returns: the name after the declaration's last arrow, so a closure parameter's own arrow is passed over, and
    /// `View` for `some View`. A method that returns nothing, or a type with no name, such as a tuple, isn't read.
    static func methods(in text: String) -> [Method] {
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let topLevel = /^(?:public )?(?:extension|(?:final )?(?:struct|enum|class|actor)) (\w+)/
        var receiver: String?
        var methods: [Method] = []
        for (index, line) in lines.enumerated() {
            if let match = line.firstMatch(of: topLevel) {
                receiver = String(match.output.1)
            }
            guard let receiver, line.hasPrefix("    public func ") else { continue }
            let end = lines[index...].firstIndex { $0.contains("{") } ?? index
            let declaration = lines[index...end].joined(separator: " ").prefix { $0 != "{" }
            guard let name = declaration.firstMatch(of: /public func (\w+)/),
                  let arrow = declaration.ranges(of: "->").last,
                  let returned = declaration[arrow.upperBound...].prefixMatch(of: /\s*(?:some\s+)?(\w+)/)
            else { continue }
            methods.append(Method(receiver: receiver, name: String(name.output.1), returns: String(returned.output.1)))
        }
        return methods
    }

    /// The shorthands `text` declares for styles in its top-level extensions, such as `primary` from
    /// `extension ButtonStyle where Self == PrimaryButtonStyle { public static var primary … }`.
    static func styleShorthands(in text: String) -> [StyleShorthand] {
        var shorthands: [StyleShorthand] = []
        var extended: (modifier: String, style: String)?
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if let match = line.firstMatch(of: /^extension (\w+) where Self == (\w+) \{/) {
                let kind = match.output.1
                extended = ("\(kind.prefix(1).lowercased())\(kind.dropFirst())", String(match.output.2))
            } else if line.hasPrefix("}") {
                extended = nil
            } else if let extended, let match = line.firstMatch(of: /^    public static (?:var|func) (\w+)/) {
                let shorthand = String(match.output.1)
                shorthands.append(.init(modifier: extended.modifier, shorthand: shorthand, style: extended.style))
            }
        }
        return shorthands
    }
}
