#if os(macOS)
import Foundation
@testable import NamusKitUI

extension WebsiteGallery {
    /// What can stop the samples' levels being read.
    enum LevelsError: Error, Equatable {
        /// No samples' view was found for the group, at `<Group>Samples.swift` in the kit's `Pages` folder.
        case noSamplesView(group: String)
        /// The group's samples' view has no case for the sample, on a line of its own, `case .name:`.
        case noCase(sample: String)
    }

    /// The level each sample sits at, read from the kit's sources, where a component's folder decides its level: a
    /// sample sits at the highest level among the kit's components its case of the samples' view names, directly or
    /// through the helpers in the same file it calls, and at ``Level/atoms`` where it names none. A component is named
    /// by the words a case writes to show it: a public type by its name; a public method a folder adds to another
    /// type, such as `presence(_:)` on ``Avatar`` among the organisms, as "Avatar.presence", by both words; a modifier
    /// a folder adds to every view, such as `concealed(_:label:)`, by its name; and a style's shorthand, such as
    /// `.buttonStyle(.primary)` for ``PrimaryButtonStyle`` among the molecules, as "buttonStyle.primary", by the
    /// modifier and the shorthand. Each counts at the level of the folder that declares it. So a component that moves
    /// folder, or a new sample that shows an organism, is placed right with nothing to list by hand.
    struct Levels {
        /// The kit's levels a component's folder can be, lowest first: pages hold the samples themselves.
        static let componentLevels: [Level] = [.atoms, .molecules, .organisms, .templates]

        /// The level of each public type of the kit, by the folder it's declared in.
        let components: [String: Level]
        /// The kit's public types each sample names, by its ``WebsiteGallery/id(of:)``.
        let names: [String: Set<String>]

        /// The kit's own levels, read from its sources: `Sources/NamusKitUI`, four folders up from this file.
        static func kit() throws -> Levels {
            let sources = URL(filePath: #filePath)
                .deletingLastPathComponent() // Pages
                .deletingLastPathComponent() // NamusKitUITests
                .deletingLastPathComponent() // Tests
                .deletingLastPathComponent()
                .appending(path: "Sources/NamusKitUI")
            return try Levels(sources: sources)
        }

        /// The levels read from a kit's sources at `sources`, with a folder for each level and the samples' views
        /// in `Pages`.
        init(sources: URL) throws {
            var components: [String: Level] = [:]
            for level in Self.componentLevels {
                let folder = sources.appending(path: level.rawValue.capitalized, directoryHint: .isDirectory)
                for text in try Self.swiftFiles(in: folder) {
                    for name in Self.publicTypes(in: text) + Self.extensionMethods(in: text)
                        + Self.styleShorthands(in: text) {
                        components[name] = level
                    }
                }
            }
            var names: [String: Set<String>] = [:]
            for group in Set(ComponentSample.allCases.map(WebsiteGallery.group(of:))) {
                let name = "\(group.prefix(1).uppercased())\(group.dropFirst())Samples.swift"
                let file = sources.appending(path: "Pages/\(name)")
                guard let text = try? String(contentsOf: file, encoding: .utf8) else {
                    throw LevelsError.noSamplesView(group: group)
                }
                for (sample, words) in Self.caseNames(in: text) {
                    names["\(group).\(sample)"] = Self.named(by: words, among: components.keys)
                }
            }
            self.components = components
            self.names = names
        }

        /// The level `sample` sits at.
        func level(of sample: ComponentSample) throws -> Level {
            let id = WebsiteGallery.id(of: sample)
            guard let named = names[id] else {
                throw LevelsError.noCase(sample: id)
            }
            let levels = named.compactMap { components[$0] }
            return Self.componentLevels.last { levels.contains($0) } ?? .atoms
        }

        /// The names of the public types declared at the top level of `text`.
        static func publicTypes(in text: String) -> [String] {
            let declaration = /^public (?:final )?(?:struct|enum|class|actor|protocol) (\w+)/.anchorsMatchLineEndings()
            return text.matches(of: declaration).map { String($0.output.1) }
        }

        /// The public methods `text` adds to other types in its top-level extensions, as "Type.method", such as
        /// "Avatar.presence" from `extension Avatar { public func presence(…) }`, and the modifiers it adds to every
        /// view by their name alone, such as "toast" from `extension View { public func toast(…) }`: a case writes
        /// `.toast(…)` on whatever view it draws.
        static func extensionMethods(in text: String) -> [String] {
            var methods: [String] = []
            var extended: String?
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if let match = line.firstMatch(of: /^extension (\w+)\s*(?::[^{]*)?\{/) {
                    extended = String(match.output.1)
                } else if line.hasPrefix("}") {
                    extended = nil
                } else if let type = extended, let match = line.firstMatch(of: /^    public func (\w+)/) {
                    methods.append(type == "View" ? String(match.output.1) : "\(type).\(match.output.1)")
                }
            }
            return methods
        }

        /// The shorthands `text` declares for styles in its top-level extensions, as "modifier.shorthand", such as
        /// "buttonStyle.primary" from `extension ButtonStyle where Self == PrimaryButtonStyle { public static var
        /// primary … }`: a case writes `.buttonStyle(.primary)` to show the style.
        static func styleShorthands(in text: String) -> [String] {
            var shorthands: [String] = []
            var modifier: String?
            for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
                if let match = line.firstMatch(of: /^extension (\w+) where Self == \w+ \{/) {
                    let style = match.output.1
                    modifier = "\(style.prefix(1).lowercased())\(style.dropFirst())"
                } else if line.hasPrefix("}") {
                    modifier = nil
                } else if let modifier, let match = line.firstMatch(of: /^    public static (?:var|func) (\w+)/) {
                    shorthands.append("\(modifier).\(match.output.1)")
                }
            }
            return shorthands
        }

        /// The components among `components` that a case naming `words` shows: those whose every word, between the
        /// dots of "Avatar.presence" or "buttonStyle.primary", it names.
        static func named(by words: Set<String>, among components: some Collection<String>) -> Set<String> {
            Set(components.filter { component in
                let parts = component.split(separator: ".").map(String.init)
                return parts.allSatisfy(words.contains)
            })
        }

        /// The words each case of the first `switch sample` in `text` names, by the case's name, with the words of
        /// the helpers in the same file it calls, and theirs in turn; string literals and comments left out.
        static func caseNames(in text: String) -> [String: Set<String>] {
            let lines = code(of: text).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let helpers = helperWords(in: lines)
            guard let start = lines.firstIndex(where: { $0.contains("switch sample {") }) else { return [:] }
            var blocks: [(cases: [String], words: Set<String>)] = []
            var depth = 0
            for (index, line) in lines.enumerated().dropFirst(start) {
                if depth == 1, let match = line.firstMatch(of: /^\s*case\s+(\.\w+(?:\s*,\s*\.\w+)*)\s*:(.*)$/) {
                    let cases = match.output.1.split(separator: ",").map {
                        String($0.trimmingCharacters(in: .whitespaces).dropFirst())
                    }
                    blocks.append((cases, words(in: String(match.output.2))))
                } else if depth >= 1, !blocks.isEmpty {
                    blocks[blocks.count - 1].words.formUnion(words(in: line))
                }
                depth += line.count { $0 == "{" } - line.count { $0 == "}" }
                if depth <= 0, index > start {
                    break
                }
            }
            var names: [String: Set<String>] = [:]
            for block in blocks {
                let expanded = expand(block.words, with: helpers)
                for sample in block.cases {
                    names[sample] = expanded
                }
            }
            return names
        }

        /// `words`, with the words of every helper among them, and of the helpers those name, once each.
        private static func expand(_ words: Set<String>, with helpers: [String: Set<String>]) -> Set<String> {
            var result = words
            var pending = Array(words)
            while let word = pending.popLast() {
                for named in helpers[word] ?? [] where !result.contains(named) {
                    result.insert(named)
                    pending.append(named)
                }
            }
            return result
        }

        /// The words of each function, computed property and type declared in `lines` with a body, by its name;
        /// all but `body`, which holds the switch itself.
        private static func helperWords(in lines: [String]) -> [String: Set<String>] {
            let declaration = /\b(?:func|var|struct|enum|class)\s+(\w+)[^{]*\{/
            var helpers: [String: Set<String>] = [:]
            for (index, line) in lines.enumerated() {
                guard let match = line.firstMatch(of: declaration), match.output.1 != "body" else { continue }
                var depth = 0
                var words = Set<String>()
                for inner in lines[index...] {
                    words.formUnion(Self.words(in: inner))
                    depth += inner.count { $0 == "{" } - inner.count { $0 == "}" }
                    if depth <= 0 {
                        break
                    }
                }
                words.remove(String(match.output.1))
                helpers[String(match.output.1), default: []].formUnion(words)
            }
            return helpers
        }

        /// `text` with its string literals emptied and its comments left out, so a word shown or said is never
        /// taken for a type named.
        static func code(of text: String) -> String {
            text.replacing(/"(?:[^"\\\n]|\\.)*"/, with: "\"\"").replacing(/\/\/[^\n]*/, with: "")
        }

        /// The identifiers in `line`.
        private static func words(in line: String) -> Set<String> {
            Set(line.matches(of: /[A-Za-z_]\w*/).map { String($0.output) })
        }

        /// The text of every Swift file under `folder`, none when it has none.
        private static func swiftFiles(in folder: URL) throws -> [String] {
            let files = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)
            var texts: [String] = []
            while let file = files?.nextObject() as? URL {
                guard file.pathExtension == "swift" else { continue }
                texts.append(try String(contentsOf: file, encoding: .utf8))
            }
            return texts
        }
    }
}
#endif
