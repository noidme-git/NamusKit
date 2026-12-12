import Foundation
import Testing

/// Each component's "Used by" line names every component of the kit that uses it, read from the code, so a reader who
/// follows a component up finds each place the kit uses it.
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

    /// The reader ended a type at a `where` clause on a line of its own, and a modifier at the line closing its
    /// parameters, so it missed what RangeSlider, `edgeSwipeAction`, `holdAction` and `toast` use.
    @Test("A declaration written over several lines uses what its body uses")
    func usesFollowDeclarationsOverSeveralLines() {
        let source = """
            public struct Meter<Value: BinaryFloatingPoint>: View
            where Value.Stride: BinaryFloatingPoint {
                public var body: some View {
                    EmptyView().surface(.card)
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
        let users = ComponentUses(files: files, components: ["Meter", "surface", "pinned"]).users["surface"] ?? []
        #expect(users.contains("Meter"), "a where clause on a line of its own is part of the type's declaration")
        #expect(users.contains("pinned"), "a modifier's body follows parameters written over several lines")
    }

    /// Most components' lines named a few of the components that use them: a check that a reader could trust them was
    /// missing.
    @Test("Every component's Used by line names each component of the kit that uses it, but the foundations'")
    func usedByNamesEveryUser() throws {
        let components = try Self.components()
        let files = try KitSources.files(withExtension: "swift")
        let uses = ComponentUses(files: files, components: Set(components.map(\.name)))
        #expect(uses.users["IconButton"]?.contains("SendButton") == true, "the kit's uses are read")
        #expect(uses.users["PrimaryButtonStyle"]?.contains("ActionBar") == true, "through a style's shorthand")
        #expect(uses.users["concealed"]?.contains("LoadedImage") == true, "through an internal view")
        let foundations = Set(components.filter { component in
            ComponentUses.foundationFolders.contains(where: component.path.hasPrefix)
        }.map(\.name))
        let named = Dictionary(grouping: components, by: \.name).mapValues { overloads in
            overloads.reduce(into: Set<String>()) { $0.formUnion($1.usedBy) }
        }
        var missing: [String] = []
        for (component, users) in uses.users.sorted(by: { $0.key < $1.key }) where !foundations.contains(component) {
            let unnamed = users.subtracting(named[component] ?? [])
            if !unnamed.isEmpty {
                missing.append("\(component): \(unnamed.sorted().joined(separator: ", "))")
            }
        }
        #expect(missing.isEmpty, "\(missing.joined(separator: "; "))")
    }
}
