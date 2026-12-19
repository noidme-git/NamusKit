import Foundation
import Testing

/// Each component's "Used by" line names every component of the kit that uses it, read from the code, so a reader who
/// follows a component up finds each place the kit uses it; only a component every view or control uses says so in a
/// sentence instead.
extension DocumentationTests {
    @Test("A component is used through internal helpers, modifiers and style shorthands, never by a word or a preview")
    func usesFollowTheCode() {
        let source = """
            public struct Card: View {
                public var body: some View {
                    CardChrome().surface(.card) // a Badge in a comment
                }
            }

            struct CardChrome: View {
                var body: some View {
                    Button("Badge") {}.buttonStyle(.primary)
                }
            }

            public struct Tile: View {
                let size: Badge.Size
                public var body: some View {
                    Card().concealed(true)
                }
            }

            extension View {
                public func surface(_ role: SurfaceRole) -> some View {
                    background(.gray)
                }

                public func concealed(_ isConcealed: Bool) -> some View {
                    surface(.overlay)
                }
            }

            extension ButtonStyle where Self == PrimaryButtonStyle {
                public static var primary: PrimaryButtonStyle { PrimaryButtonStyle() }
            }

            #Preview {
                Tile().overlay { Badge() }
            }
            """
        let components: Set = ["Card", "Tile", "Badge", "PrimaryButtonStyle", "surface", "concealed"]
        let files = [KitSources.File(path: "Molecules/Card.swift", text: source)]
        let users = ComponentUses(files: files, components: components).users
        #expect(users["surface"] == ["Card", "concealed"], "through an internal view, and inside a modifier")
        #expect(users["PrimaryButtonStyle"] == ["Card"], "by its shorthand, through an internal view")
        #expect(users["Card"] == ["Tile"], "a public component stops the way: Tile doesn't use the surface")
        #expect(users["concealed"] == ["Tile"])
        #expect(users["Badge"] == nil, "a nested type, a string, a comment and a preview don't use it")
        let pages = [KitSources.File(path: "Pages/CardSamples.swift", text: source)]
        #expect(ComponentUses(files: pages, components: components).users.isEmpty, "the pages only show components")
    }

    @Test("An internal part's users are the public components that reach it through internal code alone")
    func internalUsesFollowTheCode() {
        let source = """
            public struct Card: View {
                public var body: some View {
                    CardChrome()
                }
            }

            struct CardChrome: View {
                var body: some View {
                    Text("A card").roomy()
                }
            }

            public struct Tile: View {
                public var body: some View {
                    Card()
                }
            }

            extension View {
                func roomy() -> some View {
                    padding()
                }
            }
            """
        let files = [KitSources.File(path: "Molecules/Card.swift", text: source)]
        let uses = ComponentUses(files: files, components: ["Card", "Tile"])
        #expect(uses.users(ofInternal: "roomy") == ["Card"], "through an internal view; Tile only through Card")
        #expect(uses.users(ofInternal: "CardChrome") == ["Card"])
    }

    /// The reader ended a type at a `where` clause on a line of its own, and a modifier at the line closing its
    /// parameters, so it missed what RangeSlider, `edgeSwipeAction`, `holdAction` and `toast` use; and it ended a type
    /// at the `>` closing generic parameters written over several lines, so it read none of the templates that have
    /// such a list, nor the frame they're drawn in.
    @Test("A declaration written over several lines uses what its body uses")
    func usesFollowDeclarationsOverSeveralLines() {
        let source = """
            public struct Meter<Value: BinaryFloatingPoint>: View
            where Value.Stride: BinaryFloatingPoint {
                public var body: some View {
                    EmptyView().surface(.card)
                }
            }

            public struct Gauge<
                Label: View, Value: View
            >: View {
                public var body: some View {
                    EmptyView().surface(.bar)
                }
            }

            extension View {
                public func surface(_ role: SurfaceRole) -> some View {
                    background(.gray)
                }

                public func pinned(
                    to edge: Edge
                ) -> some View {
                    surface(.bar)
                }
            }
            """
        let files = [KitSources.File(path: "Molecules/Meter.swift", text: source)]
        let components: Set<String> = ["Meter", "Gauge", "surface", "pinned"]
        let users = ComponentUses(files: files, components: components).users["surface"] ?? []
        #expect(users.contains("Meter"), "a where clause on a line of its own is part of the type's declaration")
        #expect(users.contains("Gauge"), "so is the `>` closing generic parameters written over several lines")
        #expect(users.contains("pinned"), "a modifier's body follows parameters written over several lines")
    }

    /// The components and internal parts every kit view or every kit control uses, each with the way it does: a list
    /// of their users would name most of the kit, so their "Used by" lines say so in a sentence. Every other
    /// component, a foundation too, names each component that uses it, as does an internal part with such a line.
    static let usedByAll: [String: String] = [
        "theme": "an app installs it once, and every kit view reads it through the environment",
        "minimumHitArea": "every kit control takes its tap area through it",
        "foregroundStyle": "every kit view that draws words or a symbol colours them through it, mostly by a text look"
    ]

    /// Most components' lines named a few of the components that use them, and the foundations' weren't checked at
    /// all: a check that a reader could trust them was missing.
    @Test("A component's Used by line names each kit component that uses it, unless every view or control does")
    func usedByNamesEveryUser() throws {
        let components = try Self.components()
        let files = try KitSources.files(withExtension: "swift")
        let uses = ComponentUses(files: files, components: Set(components.map(\.name)))
        #expect(uses.users["IconButton"]?.contains("SendButton") == true, "the kit's uses are read")
        #expect(uses.users["PrimaryButtonStyle"]?.contains("ActionBar") == true, "through a style's shorthand")
        #expect(uses.users["concealed"]?.contains("LoadedImage") == true, "through an internal view")
        let named = Dictionary(grouping: components, by: \.name).mapValues { overloads in
            overloads.reduce(into: Set<String>()) { $0.formUnion($1.usedBy) }
        }
        var missing: [String] = []
        for (component, users) in uses.users.sorted(by: { $0.key < $1.key }) where Self.usedByAll[component] == nil {
            let unnamed = users.subtracting(named[component] ?? [])
            if !unnamed.isEmpty {
                missing.append("\(component): \(unnamed.sorted().joined(separator: ", "))")
            }
        }
        #expect(missing.isEmpty, "\(missing.joined(separator: "; "))")
    }

    /// An internal part's line was never checked: TextMarkRoom's named the components that took its room first and none
    /// of those since, and FilledTrack's left out RangeSlider.
    @Test("An internal part's Used by line, where it has one, names each kit component that uses it")
    func internalUsedByNamesEveryUser() throws {
        let parts = try Self.internalParts()
        #expect(parts.contains { $0.name == "FilledTrack" }, "a type's line is read")
        #expect(parts.contains { $0.name == "foregroundStyle" }, "a modifier's line is read")
        let components = Set(try Self.components().map(\.name))
        let uses = ComponentUses(files: try KitSources.files(withExtension: "swift"), components: components)
        for part in parts where Self.usedByAll[part.name] == nil {
            let unnamed = uses.users(ofInternal: part.name).subtracting(part.usedBy)
            withKnownIssue("\(part.name)'s line names only some of the components that use it") {
                #expect(unnamed.isEmpty, "\(part.name): \(unnamed.sorted().joined(separator: ", "))")
            } when: {
                Self.partsNamingSomeUsers.contains(part.name)
            }
        }
    }

    /// The internal parts whose "Used by" lines name only some of the components that use them: TextMarkRoom's names
    /// those that kept its room first, and none of those that took it since. Once its line names every one, its known
    /// issue fails: then delete this set and the known issue in ``internalUsedByNamesEveryUser()``.
    static let partsNamingSomeUsers: Set<String> = ["TextMarkRoom"]

    /// The foundations' lines were said to speak in a sentence, but named a few of their users and left the rest out.
    @Test("A component every view or control uses says so in a sentence, naming none of the kit's components")
    func usedByAllSaysSoInASentence() throws {
        let components = try Self.components()
        let names = Set(components.map(\.name))
        let parts = try Self.internalParts()
        for (component, reason) in Self.usedByAll.sorted(by: { $0.key < $1.key }) {
            let declarations = (components + parts).filter { $0.name == component }
            #expect(!declarations.isEmpty, "\(component) is one of the kit's components")
            let named = declarations.reduce(into: Set<String>()) { $0.formUnion($1.usedBy) }.intersection(names)
            #expect(named.isEmpty, "\(component)'s line names \(named.sorted()): say instead that \(reason)")
        }
    }
}
