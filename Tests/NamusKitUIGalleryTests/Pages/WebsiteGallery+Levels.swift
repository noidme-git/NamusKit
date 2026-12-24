import Foundation
@testable import NamusKitUI
@testable import NamusKitUIGallery
import NamusKitUITesting

extension WebsiteGallery {
    /// What can stop the samples' levels being read.
    enum LevelsError: Error, Equatable {
        /// No samples' view was found for the group, at `<Group>Samples.swift` in the kit's `Pages` folder, with
        /// its `<Group>Samples+*.swift` extensions.
        case noSamplesView(group: String)
        /// The group's samples' view has no case for the sample, on a line of its own, `case .name:`.
        case noCase(sample: String)
    }

    /// The level each sample sits at, read from the kit's sources, where a component's folder decides its level: a
    /// sample sits at the highest level among the kit's components its case of the samples' view names, directly or
    /// through the helpers it calls, in the view's file or its extensions (see ``KitSources/samplesViews(in:)``), and
    /// at ``Level/atoms`` where it names none. A component is named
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

        /// The kit's own levels, read from its sources and the gallery's.
        static func kit() throws -> Levels {
            try Levels(sources: KitSources.root, gallery: KitSources.gallery)
        }

        /// The levels read from a kit's sources at `sources`, with a folder for each level, and the samples' views in
        /// the gallery's pages at `gallery`.
        init(sources: URL, gallery: URL) throws {
            var components: [String: Level] = [:]
            for level in Self.componentLevels {
                let folder = sources.appending(path: level.rawValue.capitalized, directoryHint: .isDirectory)
                for file in try KitSources.files(withExtension: "swift", in: folder) {
                    let text = file.text
                    for name in KitSources.publicTypes(in: text) + Self.extensionMethods(in: text)
                        + Self.styleShorthands(in: text) {
                        components[name] = level
                    }
                }
            }
            var names: [String: Set<String>] = [:]
            let views = KitSources.samplesViews(in: try KitSources.files(withExtension: "swift", in: gallery))
            for group in Set(ComponentSample.allCases.map(WebsiteGallery.group(of:))) {
                let name = "\(group.prefix(1).uppercased())\(group.dropFirst())Samples.swift"
                guard let text = views["Pages/\(name)"] else {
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
            // A page is a screen wired from the kit's components, whichever it shows, and its types are internal.
            if case .page = sample {
                return .pages
            }
            let id = WebsiteGallery.id(of: sample)
            guard let named = names[id] else {
                throw LevelsError.noCase(sample: id)
            }
            let levels = named.compactMap { components[$0] }
            return Self.componentLevels.last { levels.contains($0) } ?? .atoms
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
            KitSources.styleShorthands(in: text).map { "\($0.modifier).\($0.shorthand)" }
        }

        /// The components among `components` that a case naming `words` shows: those whose every word, between the
        /// dots of "Avatar.presence" or "buttonStyle.primary", it names.
        static func named(by words: Set<String>, among components: some Collection<String>) -> Set<String> {
            Set(components.filter { component in
                let parts = component.split(separator: ".").map(String.init)
                return parts.allSatisfy(words.contains)
            })
        }

        /// The words each case of the first `switch sample` in `text` names, by the case's name: the words of the code
        /// it runs, its own and its helpers' (see ``KitSources/sampleCases(in:)``).
        static func caseNames(in text: String) -> [String: Set<String>] {
            KitSources.sampleCases(in: text).mapValues(KitSources.words(in:))
        }
    }
}
