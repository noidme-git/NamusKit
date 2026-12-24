import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The search template with the kit's own field in place of the system's: the field drawn, its accessories with it,
/// made with the template's own text, pinned at every text size, the system's field left off, and the screen's steps
/// following the text as they do with the system's field.
extension SearchTemplateTests {
    /// A search screen with `query` typed and the app's results `phase`: blue results and red suggestions, with the
    /// kit's field and a microphone in it where `hasField`. Each is taller than the field, so it shows past a pinned
    /// bar however the drawing lays the scroll view out under it.
    static func fieldSearch(_ query: String, phase: ContentPhase = .loaded, hasField: Bool) -> some View {
        let search = SearchTemplate(text: .constant(query), phase: phase) {
            Section {
                Rectangle().fill(Color(ComponentDirection.blue)).frame(height: 200)
            }
        } suggestions: {
            Rectangle().fill(Color(ComponentDirection.red)).frame(height: 200)
        }
        return Group {
            if hasField {
                search.searchField { text in
                    SearchField(String("Search products"), text: text, accessories: [
                        SearchField.Accessory(String("Search by voice"), systemImage: "mic") {}
                    ])
                }
            } else {
                search
            }
        }
        .frame(width: 390, height: 640)
    }

    @Test("Given the kit's field, the template draws it with its accessories; without it, no kit field shows")
    func kitField() {
        let with = AppliedAccessibilityReading.values(in: Self.fieldSearch("", hasField: true))
        #expect(with.contains(SearchFieldLook.fieldAccessibility))
        #expect(with.contains { $0.label.words?.spokenEnglish == "Search by voice" }, "the field's accessory, by name")
        let without = AppliedAccessibilityReading.values(in: Self.fieldSearch("", hasField: false))
        #expect(!without.contains(SearchFieldLook.fieldAccessibility))
    }

    @Test(
        "At the largest text size the kit's field stays on screen in every step, as the bar pins it",
        arguments: ["", "shoes"],
        [ContentPhase.loading, .loaded, .empty]
    )
    func kitFieldLargestText(query: String, phase: ContentPhase) {
        let search = Self.fieldSearch(query, phase: phase, hasField: true)
            .environment(\.dynamicTypeSize, .accessibility5)
        let applied = AppliedAccessibilityReading.values(in: search)
        #expect(applied.contains(SearchFieldLook.fieldAccessibility))
    }

    @Test("The system's field, the templates' one, is left off once the kit's is given, and shows without it")
    func systemFieldLeftOff() {
        let search = SearchTemplate(text: .constant("")) {
            EmptyView()
        }
        let system: TemplateSearchable = search.systemField
        #expect(system.text != nil)
        let withKitField = search.searchField { text in SearchField(String("Search products"), text: text) }
        #expect(withKitField.systemField.text == nil)
    }

    @Test("The template makes the kit's field with its own text, so what's typed in it is the template's")
    func kitFieldTypesTheTemplatesText() {
        let query = HeldValue("")
        var handed: Binding<String>?
        let search = SearchTemplate(text: query.binding) {
            EmptyView()
        }
        .searchField { text in
            handed = text
            return SearchField(String("Search products"), text: text)
        }
        _ = AppliedAccessibilityReading.values(in: search.frame(width: 390, height: 640))
        handed?.wrappedValue = "shoes"
        #expect(handed != nil, "the template drew the field")
        #expect(query.value == "shoes")
    }

    @Test("With the kit's field, idle shows the suggestions and a search its results, as with the system's")
    func kitFieldSteps() throws {
        func shows(_ query: String) throws -> (suggestions: Bool, results: Bool) {
            let pixels = try ComponentDirection.draw(
                Self.fieldSearch(query, hasField: true),
                in: .solid,
                direction: .leftToRight
            )
            return (
                pixels.centreColumn(of: ComponentDirection.red) != nil,
                pixels.centreColumn(of: ComponentDirection.blue) != nil
            )
        }
        let idle = try shows("")
        #expect(idle.suggestions && !idle.results)
        let found = try shows("shoes")
        #expect(!found.suggestions && found.results)
    }

    @Test("The kit's field sits above the suggestions, in both directions", arguments: ComponentDirection.directions)
    func kitFieldAbove(direction: LayoutDirection) throws {
        func firstSuggestionRow(hasField: Bool) throws -> Int {
            let search = Self.fieldSearch("", hasField: hasField)
            let pixels = try ComponentDirection.draw(search, in: .solid, direction: direction)
            return try #require(pixels.rows(showing: ComponentDirection.red).first)
        }
        #expect(try firstSuggestionRow(hasField: true) > firstSuggestionRow(hasField: false), "\(direction)")
    }
}
