import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The search template with the kit's own field in place of the system's: the field drawn, its accessories with it,
/// and the screen's steps following the text as they do with the system's field.
extension SearchTemplateTests {
    /// A search screen with `query` typed: blue results and red suggestions, with the kit's field and a microphone in
    /// it where `hasField`. Each is taller than the field, so it shows past a pinned bar however the drawing lays the
    /// scroll view out under it.
    static func fieldSearch(_ query: String, hasField: Bool) -> some View {
        let search = SearchTemplate(text: .constant(query)) {
            Section {
                Rectangle().fill(Color(ComponentDirection.blue)).frame(height: 200)
            }
        } suggestions: {
            Rectangle().fill(Color(ComponentDirection.red)).frame(height: 200)
        }
        return Group {
            if hasField {
                search.searchField(SearchField(String("Search products"), text: .constant(query), accessories: [
                    SearchField.Accessory(String("Search by voice"), systemImage: "mic") {}
                ]))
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
