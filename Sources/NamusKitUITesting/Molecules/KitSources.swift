import Foundation

/// NamusKitUI's sources, read as text: the one reader the documentation tests, the gallery's levels and the source
/// checks share, so all see the kit's files, its public types, its code and its words the same way. Tests at every
/// level use it, such as a molecule's check that it swaps its symbols through the theme, and the gallery's.
package enum KitSources {
    /// The package's sources, `Sources`, two folders up from this file.
    private static let sources = URL(filePath: #filePath)
        .deletingLastPathComponent() // Molecules
        .deletingLastPathComponent() // NamusKitUITesting
        .deletingLastPathComponent()

    /// The kit's sources, `Sources/NamusKitUI`.
    package static let root = sources.appending(path: "NamusKitUI")

    /// The gallery's pages and samples, `Sources/NamusKitUIGallery/Pages`, which use the kit as an app does.
    package static let gallery = sources.appending(path: "NamusKitUIGallery/Pages")

    /// A file of the kit's sources.
    package struct File {
        /// Where it is under its kit's folder, such as "Atoms/Icon.swift".
        package let path: String
        /// Its text.
        package let text: String

        /// The file at `path` holding `text`.
        package init(path: String, text: String) {
            self.path = path
            self.text = text
        }
    }

    /// Every file under `folder`, the kit's sources by default, with `pathExtension`, by its path under the folder of
    /// the kit that holds it, such as "Atoms/Icon.swift" or the gallery's "Pages/BaseSamples.swift"; none when it has
    /// none.
    package static func files(withExtension pathExtension: String, in folder: URL = root) throws -> [File] {
        let base = sources.standardizedFileURL.pathComponents.count + 1
        let enumerator = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
        var files: [File] = []
        while let url = enumerator?.nextObject() as? URL {
            guard url.pathExtension == pathExtension else { continue }
            let path = url.standardizedFileURL.pathComponents.dropFirst(base).joined(separator: "/")
            files.append(File(path: path, text: try String(contentsOf: url, encoding: .utf8)))
        }
        return files.sorted { $0.path < $1.path }
    }

    /// The log categories the kit's Swift files declare, at every level, and the gallery's, as
    /// `static let category = "ui.chip"`; an empty one too, so a category left blank is still found.
    package static func declaredCategories() throws -> Set<String> {
        let declaration = /static let category = "([^"]*)"/
        let files = try files(withExtension: "swift") + files(withExtension: "swift", in: gallery)
        return Set(files.flatMap { file in
            file.text.matches(of: declaration).map { String($0.output.1) }
        })
    }

    /// The names of the public types declared at the top level of `text`.
    package static func publicTypes(in text: String) -> [String] {
        let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
        return text.matches(of: declaration).map { String($0.output.1) }
    }

    /// `text` with its string literals emptied, those over several lines first, and its comments left out, so a word
    /// shown or said is never taken for a type named.
    package static func code(of text: String) -> String {
        text.replacing(/"""[\s\S]*?"""/, with: "\"\"")
            .replacing(/"(?:[^"\\\n]|\\.)*"/, with: "\"\"")
            .replacing(/\/\/[^\n]*/, with: "")
    }

    /// The identifiers in `text`.
    package static func words(in text: String) -> Set<String> {
        Set(text.matches(of: /[A-Za-z_]\w*/).map { String($0.output) })
    }

    /// A shorthand an extension declares for a style: `primary` for ``PrimaryButtonStyle``, which a view writes as
    /// `.buttonStyle(.primary)`.
    package struct StyleShorthand: Hashable {
        /// The modifier that takes the style: "buttonStyle".
        package let modifier: String
        /// The shorthand: "primary".
        package let shorthand: String
        /// The style's type: "PrimaryButtonStyle".
        package let style: String

        /// The shorthand `shorthand` that `modifier` takes for `style`.
        package init(modifier: String, shorthand: String, style: String) {
            self.modifier = modifier
            self.shorthand = shorthand
            self.style = style
        }
    }

    /// A public method a top-level type or extension declares: `photo(_:)` on ``Avatar``, which returns a
    /// ``DecoratedAvatar``, or `watermark(_:)` on `View`, a modifier any view takes.
    package struct Method: Hashable {
        /// The type whose body or extension declares it: "Avatar", or "View" for a modifier on every view.
        package let receiver: String
        /// Its name: "photo".
        package let name: String
        /// The name of the type it returns: "DecoratedAvatar", or "View" for `some View`.
        package let returns: String

        /// The method `name` on `receiver`, returning `returns`.
        package init(receiver: String, name: String, returns: String) {
            self.receiver = receiver
            self.name = name
            self.returns = returns
        }
    }

    /// The public methods `text` declares one level inside its top-level types and extensions, each with the type it
    /// returns: the name after the declaration's last arrow, so a closure parameter's own arrow is passed over, and
    /// `View` for `some View`. A method that returns nothing, or a type with no name, such as a tuple, isn't read.
    package static func methods(in text: String) -> [Method] {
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
    package static func styleShorthands(in text: String) -> [StyleShorthand] {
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
