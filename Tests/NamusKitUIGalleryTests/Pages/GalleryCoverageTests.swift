import Foundation
import NamusKitUITesting
import Testing

/// The accessibility, log and rendering coverage tests reach a component only through the gallery's samples, so each
/// public view, style, shape and modifier has at least one: these tests read the components the kit's files declare
/// against the code the samples run.
struct GalleryCoverageTests {
    /// The levels whose every component has a sample: every level but the pages, which hold the samples themselves.
    static let levelsWithSamples: Set<String> = ["Atoms", "Molecules", "Organisms", "Templates"]

    /// The components no sample shows, with why: each is applied around every sample, only sets what the views under
    /// it read, or is driven by tests of its own.
    static let withoutSamples: [String: String] = [
        "log": "It hands the views under it a log; LogCoverageTests draws every sample under one",
        "theme": "It hands the views under it a theme; ComponentRenderingTests draws every sample under each family",
        "bannerAnnounces": "It sets when the banners under it announce themselves; BannerTests check each setting",
        "toast": "It shows a Toast over a view for a time; the toast samples draw that Toast, and ToastTests and "
            + "LogCoverageTests drive the modifier",
        "reportSheet": "It presents the report form in a sheet; the report form's sample draws that form, and "
            + "ReportSheetTests and LogCoverageTests drive the modifier"
    ]

    /// The code the gallery's samples run: each case of the samples' views, with the helpers it calls in the view's
    /// file or its extensions (see ``KitSources/samplesViews(in:)`` and ``KitSources/sampleCases(in:)``).
    static func sampleCode() throws -> [String] {
        KitSources.samplesViews(in: try KitSources.files(withExtension: "swift", in: KitSources.gallery)).values
            .flatMap { KitSources.sampleCases(in: $0).values }
    }

    /// The components among `components` that the samples' `cases` show, each case's code read alone. A case calls one
    /// of the kit's `methods` where it applies it, as `.watermark(` or `.holdAction {`, and names the type that
    /// declares it, as every view is `View`. A type shows by its name, or where a case calls a method that returns it,
    /// as `Avatar(name).presence(.online)` shows ``DecoratedAvatar``. A modifier, named in lower case, shows only where
    /// a case calls it, never by a case, a property or a variable that shares its name, and one the kit declares on its
    /// own type only on that type, so an avatar's `photo(_:)` never shows a ``SearchSuggestionRow``'s. A style also
    /// shows where its modifier takes one of `shorthands` for it, as `.buttonStyle(.primary)` shows
    /// ``PrimaryButtonStyle``, never by the two words apart.
    static func shown(
        among components: Set<String>,
        in cases: [String],
        shorthands: [KitSources.StyleShorthand],
        methods: [KitSources.Method]
    ) -> Set<String> {
        var shown: Set<String> = []
        for code in cases {
            let words = KitSources.words(in: code)
            let applied = Set(code.matches(of: /\.(\w+)\s*[({]/).map { String($0.output.1) })
            let styled: Set<String> = Set(code.matches(of: /\.(\w+)\(/).compactMap { call in
                code[call.range.upperBound...].prefixMatch(of: /\s*\.(\w+)/).map { "\(call.output.1).\($0.output.1)" }
            })
            let called = methods.filter { method in
                applied.contains(method.name) && (method.receiver == "View" || words.contains(method.receiver))
            }
            shown.formUnion(components.filter { component in
                guard component.first?.isUppercase == true else {
                    return called.contains { $0.name == component && $0.returns == "View" }
                }
                return words.contains(component) || called.contains { $0.returns == component }
                    || shorthands.contains { shorthand in
                        shorthand.style == component
                            && styled.contains("\(shorthand.modifier).\(shorthand.shorthand)")
                    }
            })
        }
        return shown
    }

    /// TextButtonStyle merged with no sample, so no coverage test drew it: nothing read the components against the
    /// samples. Then `toast(item:edge:duration:content:)` and `theme(_:)` passed for a case and a property in the
    /// samples that shared their names, though no sample applied either.
    /// Then DecoratedAvatar, SearchSuggestionPhotoRow, qrCodeCopyable(_:) and onZoomChange(_:) merged with none, while
    /// only the atoms' and the molecules' were read. Then DecoratedAvatar was kept off the check for samples nothing
    /// read, and a suggestion's photo counted as shown by an avatar's.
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
        let methods = try KitSources.files(withExtension: "swift").flatMap { KitSources.methods(in: $0.text) }
        let shown = Self.shown(among: components, in: try Self.sampleCode(), shorthands: shorthands, methods: methods)
        try #require(
            shown.isSuperset(of: ["PrimaryButtonStyle", "watermark", "DecoratedAvatar"]),
            "a shorthand, a modifier and a type a method returns, applied"
        )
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
        let cases = Array(KitSources.sampleCases(in: source).values)
        let methods = ["toast", "watermark", "theme", "log"].map { name in
            KitSources.Method(receiver: "View", name: name, returns: "View")
        }
        let shorthands = [
            KitSources.StyleShorthand(modifier: "buttonStyle", shorthand: "primary", style: "PrimaryButtonStyle"),
            KitSources.StyleShorthand(modifier: "buttonStyle", shorthand: "secondary", style: "SecondaryButtonStyle")
        ]
        let components: Set = [
            "Toast", "watermark", "SecondaryButtonStyle", "PrimaryButtonStyle", "toast", "theme", "log", "skeleton"
        ]
        let shown = Self.shown(among: components, in: cases, shorthands: shorthands, methods: methods)
        #expect(shown == ["Toast", "watermark", "SecondaryButtonStyle"])
    }

    /// DecoratedAvatar, which only the avatar's methods return, was kept off the check by hand, and a suggestion row's
    /// photo counted as shown by an avatar's, so its one sample could go with nothing failing. Misses a case that names
    /// a type and applies the method to something else beside it.
    @Test("A type shows where a case applies a method that returns it, and a type's own modifier only on that type")
    func samplesShowWhatTheirMethodsReturn() {
        let methods = KitSources.methods(in: """
            extension Avatar {
                public func photo(_ reference: ImageReference?) -> DecoratedAvatar {
                    DecoratedAvatar(self).photo(reference)
                }

                public func ring(_ ring: AvatarRing) -> DecoratedAvatar {
                    DecoratedAvatar(self).ring(ring)
                }
            }

            extension SearchSuggestionRow {
                public func photo(_ reference: ImageReference?) -> some View {
                    SearchSuggestionPhotoRow(row: self, reference: reference)
                }
            }
            """)
        let components: Set = ["DecoratedAvatar", "photo"]
        let avatar = "Avatar(Self.name).photo(Self.picture)"
        let gauge = "ProgressView(value: 0.4).progressViewStyle(.ring(tone: .danger))"
        let suggestion = "SearchSuggestionRow(Self.suggestion, index: 4, onChoose: {}).photo(Self.picture)"
        #expect(Self.shown(among: components, in: [avatar], shorthands: [], methods: methods) == ["DecoratedAvatar"])
        #expect(Self.shown(among: components, in: [gauge], shorthands: [], methods: methods).isEmpty)
        #expect(Self.shown(among: components, in: [suggestion], shorthands: [], methods: methods) == ["photo"])
    }

    /// The avatar's methods were never read, so what they return was named by hand; a closure parameter's arrow comes
    /// before the one that says what a method returns.
    @Test("A public method is read with the type that declares it and the type after its declaration's last arrow")
    func methodsAreReadWithWhatTheyReturn() {
        let source = """
            public struct Avatar: View {
                public var body: some View {
                    Circle()
                }

                public func editable(
                    action: @escaping () -> Void
                ) -> DecoratedAvatar {
                    DecoratedAvatar(self)
                }

                public struct Mark {
                    public func label() -> Text {
                        Text(verbatim: "")
                    }
                }
            }

            extension View {
                public func watermark(_ text: Text) -> some View {
                    overlay { text }
                }

                func roomy() -> some View {
                    padding()
                }
            }
            """
        #expect(KitSources.methods(in: source) == [
            KitSources.Method(receiver: "Avatar", name: "editable", returns: "DecoratedAvatar"),
            KitSources.Method(receiver: "View", name: "watermark", returns: "View")
        ])
    }

    /// The offer card's seven samples share one case whose names run over two lines, and the reader read a case only
    /// from a line that ends its names: none of the seven had a case, and their card counted as the bubbles' code.
    @Test("A case whose names run over lines is read whole: each name is a sample of the case's code")
    func casesRunningOverLinesAreReadWhole() {
        let source = """
            struct OfferSampleView: View {
                var body: some View {
                    switch sample {
                    case .open, .countered,
                         .accepted,
                         .expired:
                        OfferCard(Self.offer)
                    case .entry:
                        OfferEntry(Self.offer)
                    }
                }
            }
            """
        let cases = KitSources.sampleCases(in: source)
        #expect(Set(cases.keys) == ["open", "countered", "accepted", "expired", "entry"])
        for name in ["open", "countered", "accepted", "expired"] {
            #expect(KitSources.words(in: cases[name] ?? "").contains("OfferCard"), "\(name)")
        }
        #expect(!KitSources.words(in: cases["entry"] ?? "").contains("OfferCard"), "a case after them keeps its own")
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
