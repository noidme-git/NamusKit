import Foundation
import Testing

/// The accessibility, log and rendering coverage tests reach a component only through the gallery's samples, so each
/// public view, style, shape and modifier has at least one: these tests read the components the kit's files declare
/// against the names its samples use.
struct GalleryCoverageTests {
    /// The levels whose every component has a sample: the atoms and the molecules, for now. The organisms join once
    /// each of theirs has one.
    static let levelsWithSamples: Set<String> = ["Atoms", "Molecules"]

    /// The modifiers no sample shows, with why: each only sets what the views under it read, and draws nothing.
    static let withoutSamples: [String: String] = [
        "log": "It hands the views under it a log; LogCoverageTests draws every sample under one",
        "bannerAnnounces": "It sets when the banners under it announce themselves; BannerTests check each setting"
    ]

    /// The words the gallery's samples write as code, outside their strings and comments: the names of the types,
    /// modifiers and style shorthands they use.
    static func sampleWords() throws -> Set<String> {
        let pages = KitSources.root.appending(path: "Pages", directoryHint: .isDirectory)
        let samples = try KitSources.files(withExtension: "swift", in: pages)
            .filter { $0.path.hasSuffix("Samples.swift") }
        return samples.reduce(into: []) { words, file in
            words.formUnion(KitSources.words(in: KitSources.code(of: file.text)))
        }
    }

    /// Whether samples writing `words` show `component`: by its name, or, for a style, by one of `shorthands` for it,
    /// the modifier and the shorthand both, as `.buttonStyle(.primary)` shows ``PrimaryButtonStyle``.
    static func isShown(
        _ component: String,
        by words: Set<String>,
        shorthands: [KitSources.StyleShorthand]
    ) -> Bool {
        words.contains(component) || shorthands.contains { shorthand in
            shorthand.style == component && words.contains(shorthand.modifier) && words.contains(shorthand.shorthand)
        }
    }

    /// TextButtonStyle merged with no sample, so no coverage test drew it: nothing read the components against the
    /// samples.
    @Test("Every public view, style, shape and modifier of an atom or a molecule is shown by a gallery sample")
    func everyComponentHasASample() throws {
        let declared = try DocumentationTests.components().filter { component in
            Self.levelsWithSamples.contains(String(component.path.prefix { $0 != "/" }))
        }
        let components = Set(declared.map(\.name))
        try #require(components.isSuperset(of: ["Icon", "ListRow", "watermark"]), "atoms, molecules and modifiers")
        let words = try Self.sampleWords()
        let shorthands = try KitSources.files(withExtension: "swift")
            .flatMap { KitSources.styleShorthands(in: $0.text) }
        let shown = components.filter { Self.isShown($0, by: words, shorthands: shorthands) }
        try #require(shown.contains("PrimaryButtonStyle"), "a style shown by its shorthand counts")
        let missing = components.subtracting(shown).subtracting(Self.withoutSamples.keys)
        #expect(missing.isEmpty, "\(missing.sorted())")
        for (modifier, reason) in Self.withoutSamples {
            #expect(components.contains(modifier), "\(modifier) is no longer a component here: take it off the list")
            #expect(shown.contains(modifier) == false, "\(modifier) has a sample now: take it off the list")
            #expect(reason.isEmpty == false, "\(modifier)")
        }
    }
}
