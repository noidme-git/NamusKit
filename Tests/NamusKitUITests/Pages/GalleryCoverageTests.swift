import Foundation
import Testing

/// The accessibility, log and rendering coverage tests reach a component only through the gallery's samples, so each
/// public view, style, shape and modifier has at least one: these tests read the components the kit's files declare
/// against the code the samples run.
struct GalleryCoverageTests {
    /// The levels whose every component has a sample: every level but the pages, which hold the samples themselves.
    static let levelsWithSamples: Set<String> = ["Atoms", "Molecules", "Organisms", "Templates"]

    /// The components no sample shows by name, with why: each is applied around every sample, only sets what the views
    /// under it read, is driven by tests of its own, or is the type a method returns, which samples apply.
    static let withoutSamples: [String: String] = [
        "log": "It hands the views under it a log; LogCoverageTests draws every sample under one",
        "theme": "It hands the views under it a theme; ComponentRenderingTests draws every sample under each family",
        "bannerAnnounces": "It sets when the banners under it announce themselves; BannerTests check each setting",
        "toast": "It shows a Toast over a view for a time; the toast samples draw that Toast, and ToastTests and "
            + "LogCoverageTests drive the modifier",
        "DecoratedAvatar": "It's what photo(_:), presence(_:), ring(_:) and editable(action:) on an Avatar return; the "
            + "people samples apply them, alone and together",
        "SearchSuggestionPhotoRow": "It's what photo(_:) on a SearchSuggestionRow returns; a suggestion sample "
            + "applies it"
    ]

    /// The code the gallery's samples run: each case of the samples' views, with the helpers it calls in the view's
    /// file or its extensions (see ``KitSources/samplesViews(in:)`` and ``KitSources/sampleCases(in:)``).
    static func sampleCode() throws -> [String] {
        let pages = KitSources.root.appending(path: "Pages", directoryHint: .isDirectory)
        return KitSources.samplesViews(in: try KitSources.files(withExtension: "swift", in: pages)).values
            .flatMap { KitSources.sampleCases(in: $0).values }
    }

    /// The components among `components` that `code` shows. A type shows by its name. A modifier, named in lower case,
    /// shows only where it's applied, as `.watermark(` or `.holdAction {`, never by a case, a property or a variable
    /// that shares its name. A style also shows where its modifier takes one of `shorthands` for it, as
    /// `.buttonStyle(.primary)` shows ``PrimaryButtonStyle``, never by the two words apart.
    static func shown(
        among components: Set<String>,
        in code: String,
        shorthands: [KitSources.StyleShorthand]
    ) -> Set<String> {
        let words = KitSources.words(in: code)
        let applied = Set(code.matches(of: /\.(\w+)\s*[({]/).map { String($0.output.1) })
        let styled: Set<String> = Set(code.matches(of: /\.(\w+)\(/).compactMap { call in
            code[call.range.upperBound...].prefixMatch(of: /\s*\.(\w+)/).map { "\(call.output.1).\($0.output.1)" }
        })
        return components.filter { component in
            guard component.first?.isUppercase == true else { return applied.contains(component) }
            return words.contains(component) || shorthands.contains { shorthand in
                shorthand.style == component && styled.contains("\(shorthand.modifier).\(shorthand.shorthand)")
            }
        }
    }

    /// TextButtonStyle merged with no sample, so no coverage test drew it: nothing read the components against the
    /// samples. Then `toast(item:edge:duration:content:)` and `theme(_:)` passed for a case and a property in the
    /// samples that shared their names, though no sample applied either.
    /// Then DecoratedAvatar, SearchSuggestionPhotoRow, qrCodeCopyable(_:) and onZoomChange(_:) merged with none, while
    /// only the atoms' and the molecules' were read.
    @Test("Every public view, style, shape and modifier, at every level but the pages, is shown by a gallery sample")
    func everyComponentHasASample() throws {
        let declared = try DocumentationTests.components().filter { component in
            Self.levelsWithSamples.contains(String(component.path.prefix { $0 != "/" }))
        }
        let components = Set(declared.map(\.name))
        try #require(
            components.isSuperset(of: ["Icon", "ListRow", "ActionBar", "ListTemplate", "watermark"]),
            "atoms, molecules, organisms, templates and modifiers"
        )
        let shorthands = try KitSources.files(withExtension: "swift")
            .flatMap { KitSources.styleShorthands(in: $0.text) }
        let code = try Self.sampleCode().joined(separator: "\n")
        let shown = Self.shown(among: components, in: code, shorthands: shorthands)
        try #require(shown.isSuperset(of: ["PrimaryButtonStyle", "watermark"]), "a shorthand and a modifier applied")
        let missing = components.subtracting(shown).subtracting(Self.withoutSamples.keys)
        #expect(missing.isEmpty, "\(missing.sorted())")
        for (component, reason) in Self.withoutSamples {
            #expect(components.contains(component), "\(component) is no longer a component here: take it off the list")
            #expect(shown.contains(component) == false, "\(component) has a sample now: take it off the list")
            #expect(reason.isEmpty == false, "\(component)")
        }
    }

    /// A sample's property named `theme`, a variable named `log`, and a shorthand's word written apart from its
    /// modifier each counted as showing a component of that name.
    @Test("A sample shows a modifier where it applies it, and a style where its modifier takes the shorthand")
    func samplesShowWhatTheyApply() {
        let source = """
            enum DemoSample {
                case toast
                case framed
            }

            struct DemoSampleView: View {
                let sample: DemoSample
                let theme: Theme

                var body: some View {
                    switch sample {
                    case .toast:
                        Toast(Self.saved).padding(theme.spacing.small)
                    case .framed:
                        let log = Log.disabled
                        framed(Text(verbatim: "skeleton"), primary: log)
                    }
                }

                private func framed(_ content: some View, primary: Log) -> some View {
                    content.watermark(Self.words).buttonStyle(.secondary)
                }
            }
            """
        let code = KitSources.sampleCases(in: source).values.joined(separator: "\n")
        let shorthands = [
            KitSources.StyleShorthand(modifier: "buttonStyle", shorthand: "primary", style: "PrimaryButtonStyle"),
            KitSources.StyleShorthand(modifier: "buttonStyle", shorthand: "secondary", style: "SecondaryButtonStyle")
        ]
        let components: Set = [
            "Toast", "watermark", "SecondaryButtonStyle", "PrimaryButtonStyle", "toast", "theme", "log", "skeleton"
        ]
        let shown = Self.shown(among: components, in: code, shorthands: shorthands)
        #expect(shown == ["Toast", "watermark", "SecondaryButtonStyle"])
    }

    /// The readers took a samples' view alone, so a case's drawing had to stay in that one file, which grew past lint's
    /// length; a drawing moved to an extension counted as shown by nothing.
    @Test("A samples' view is read with its extensions beside it, never another view's or another folder's")
    func samplesViewsReadTheirExtensions() throws {
        let view = KitSources.File(path: "Pages/CardSamples.swift", text: """
            struct CardSampleView: View {
                var body: some View {
                    switch sample {
                    case .shelf:
                        shelf
                    }
                }
            }
            """)
        let shelves = KitSources.File(path: "Pages/CardSamples+Shelves.swift", text: """
            extension CardSampleView {
                var shelf: some View {
                    Shelf(items: [])
                }
            }
            """)
        let others = [
            KitSources.File(path: "Pages/TileSamples+Shelves.swift", text: "var shelf: some View { Banner() }"),
            KitSources.File(path: "Pages/Lists/CardSamples+Rows.swift", text: "var shelf: some View { Badge() }"),
            KitSources.File(path: "Pages/CardSamplesData.swift", text: "var shelf: some View { Chip() }")
        ]
        let views = KitSources.samplesViews(in: [shelves] + others + [view])
        #expect(Set(views.keys) == ["Pages/CardSamples.swift"])
        let text = try #require(views["Pages/CardSamples.swift"])
        let shelf = KitSources.words(in: try #require(KitSources.sampleCases(in: text)["shelf"]))
        #expect(shelf.contains("Shelf"), "the extension's helper")
        #expect(shelf.isDisjoint(with: ["Banner", "Badge", "Chip"]), "only its own extensions")
    }
}
