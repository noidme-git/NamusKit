import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The shop's search: the recent searches before anything is typed, products suggested with their photos, the part of
/// their names that matched and where they're found, the microphone's reason while it isn't allowed, what it writes,
/// and its drawing in both directions.
@MainActor
struct ProductSearchPageTests {
    @Test("Nothing typed, the recent searches show; one chosen is searched again, and one can be removed")
    func recents() {
        var search = ProductSearch(.idle)
        #expect(search.query.isEmpty)
        #expect(search.recents == ["running shoes", "cotton kurta", "steel bottle"])
        search.removeRecent(at: 1)
        #expect(search.recents == ["running shoes", "steel bottle"])
        search.choose(recentAt: 1)
        #expect(search.query == "steel bottle")
    }

    @Test("Typed, the products whose names hold the words show, at most five, each with the part matched and its aisle")
    func suggestions() {
        let search = ProductSearch(.suggestions)
        #expect(search.query == "cotton")
        #expect(search.suggestions.map(\.product.id) == ["p01", "p06", "p10", "p16", "p20"])
        #expect(search.suggestions.allSatisfy { $0.highlights == [0..<6] })
        #expect(search.suggestions.map(\.aisle) == ["Clothing", "Clothing", "Home", "Accessories", "Home"])
        var other = ProductSearch(.idle)
        other.query = "Mug"
        #expect(other.suggestions.map(\.product.id) == ["p08"])
        #expect(other.suggestions.first?.highlights == [8..<11], "in the middle of \"Ceramic mug\", whatever the case")
        other.query = "a"
        #expect(other.suggestions.count == 5)
    }

    @Test("A search that finds nothing is the empty page, and one of spaces is still idle")
    func noResults() {
        #expect(ProductSearch(.noResults).phase == .empty)
        #expect(ProductSearch(.suggestions).phase == .loaded)
        var spaces = ProductSearch(.idle)
        spaces.query = "   "
        #expect(spaces.phase == .loaded)
    }

    @Test("Opening a product found keeps the search among the recent ones, newest first, once")
    func remember() {
        var search = ProductSearch(.suggestions)
        search.remember()
        #expect(search.recents == ["cotton", "running shoes", "cotton kurta", "steel bottle"])
        search.remember()
        #expect(search.recents.count == 4)
    }

    @Test("The field holds search by voice and by photo; voice, while the microphone isn't allowed, says why")
    func accessories() {
        let allowed = ProductSearchPage.accessories(for: ProductSearch(.idle))
        #expect(allowed.map(\.systemImage) == ["mic", "camera"])
        #expect(allowed.allSatisfy { $0.disabledReason == nil })
        let denied = ProductSearchPage.accessories(for: ProductSearch(.voiceDenied))
        #expect(denied.first?.disabledReason != nil)
        #expect(denied.last?.disabledReason == nil, "the camera stays as it is")
    }

    @Test(
        "Each state draws the kit's field with its accessories in the search template, and writes none of its words",
        arguments: ProductSearchState.allCases
    )
    func states(state: ProductSearchState) {
        let entries = PageChecks.entries(of: NavigationStack { ProductSearchPage(state: state) })
        let written = PageChecks.written(entries, in: SearchTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        let searched = ["cotton", "running shoes", "steel bottle", "umbrella"]
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + searched)
        let applied = AppliedAccessibilityReading.values(
            in: ProductSearchPage(state: state).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(SearchFieldLook.fieldAccessibility))
        let names = applied.compactMap { $0.label.words?.spokenEnglish }
        #expect(names.contains("Search by voice") && names.contains("Search by photo"))
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProductSearchState.allCases
    )
    func draws(state: ProductSearchState) throws {
        try PhoneScreen.expectDraws(ProductSearchPage(state: state))
    }
}
