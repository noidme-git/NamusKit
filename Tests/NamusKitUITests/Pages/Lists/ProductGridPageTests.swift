import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The product grid: what each state shows, how filters, sorting and paging change the cards, what it writes, and
/// its drawing in both directions and at the largest text size.
@MainActor
struct ProductGridPageTests {
    @Test("The results show the first twelve of the twenty-four products, and twelve more as the end comes into view")
    func paging() {
        var results = ProductGridResults(.results)
        #expect(results.matches.count == 24)
        #expect(results.shown.count == ProductGridResults.pageSize)
        #expect(results.hasMore)
        results.loadMore()
        #expect(results.shown.count == 24)
        #expect(!results.hasMore)
        #expect(results.phase == .loaded)
    }

    @Test("A filter keeps only what it lets through, and starts the grid again from its first page")
    func filtering() {
        var results = ProductGridResults(.results)
        results.loadMore()
        var selection = FilterSelection()
        selection.set(.options([SampleColour.indigo.rawValue]), for: SampleShop.colourFacet)
        results.selection = selection
        #expect(!results.matches.isEmpty)
        #expect(results.matches.allSatisfy { $0.colour == .indigo })
        #expect(results.shown.count == min(results.matches.count, ProductGridResults.pageSize))
        selection.set(.range(0...500), for: SampleShop.priceFacet)
        #expect(results.count(matching: selection) == results.matches.filter { $0.price <= 500 }.count)
        selection.set(.minimumRating(4), for: SampleShop.ratingFacet)
        let picked = ProductGridResults(.results).matches.filter {
            $0.colour == .indigo && $0.price <= 500 && $0.rating >= 4
        }
        #expect(results.count(matching: selection) == picked.count)
    }

    @Test("Sorting by price orders every card by it; by relevance, paid placements come first")
    func sorting() {
        var results = ProductGridResults(.sponsored)
        #expect(results.matches.prefix(2).allSatisfy { $0.isSponsored })
        #expect(results.matches.filter(\.isSponsored).count == 2)
        results.sort = SampleSort.priceLowToHigh.rawValue
        #expect(results.matches.map(\.price) == results.matches.map(\.price).sorted())
        results.sort = SampleSort.priceHighToLow.rawValue
        #expect(results.matches.map(\.price) == results.matches.map(\.price).sorted(by: >))
        results.sort = SampleSort.rating.rawValue
        #expect(results.matches.map(\.rating) == results.matches.map(\.rating).sorted(by: >))
    }

    @Test("Only the sponsored state marks paid placements, and every one it marks says so on its card")
    func sponsored() {
        #expect(!ProductGridResults(.results).matches.contains { $0.isSponsored })
        let sponsored = ProductGridResults(.sponsored).shown.filter(\.isSponsored)
        #expect(sponsored.count == 2)
        #expect(sponsored.allSatisfy { $0.summary.isSponsored })
    }

    @Test("The sold-out state shows products that can't be bought as sold out, never hidden")
    func soldOut() {
        let results = ProductGridResults(.outOfStock)
        #expect(results.matches.count == 24)
        #expect(results.matches.filter { $0.stock == .outOfStock }.count == 3)
        #expect(results.matches.contains { $0.stock == .limited(remaining: 2) })
        #expect(ProductGridResults(.results).matches.allSatisfy { $0.stock == .inStock })
    }

    @Test("Filters that match nothing show the empty content, and clearing them brings the results back")
    func noResults() {
        var results = ProductGridResults(.noResults)
        #expect(results.matches.isEmpty)
        #expect(results.phase == .empty)
        results.clearFilters()
        #expect(results.phase == .loaded)
        #expect(results.matches.count == 24)
    }

    @Test("Clear Filters on the empty grid writes how many filters applied, at info, never which, then clears them")
    func clearFiltersWritten() {
        let log = ComponentLog()
        var results = ProductGridResults(.noResults)
        let applied = results.selection.appliedCount
        #expect(applied > 0)
        ProductGridPage.clearFilters(&results, events: PageEvents(log: log.log))
        #expect(results.selection.appliedCount == 0)
        #expect(results.phase == .loaded)
        #expect(log.written == [LogCoverageTests.Written(.info, "filtersCleared count=\(applied)")])
        #expect(log.sink.entries.allSatisfy { $0.category == PageEvents.category })
    }

    @Test("A failure shows the failure content, and trying again loads the results")
    func failure() {
        var results = ProductGridResults(.failed)
        #expect(results.phase == .failed)
        results.reload()
        #expect(results.phase == .loaded)
        #expect(ProductGridResults(.loading).phase == .loading)
        #expect(ProductGridResults(.offline).phase == .offline(lastUpdated: SampleShop.moment))
    }

    @Test("A card saved is saved until it's saved again, and a card added stays in the cart")
    func savedAndAdded() {
        var results = ProductGridResults(.results)
        let first = results.shown[0].id
        results[isSaved: first] = true
        #expect(results[isSaved: first])
        results[isSaved: first] = false
        #expect(!results[isSaved: first])
        results.add(first)
        #expect(results.isInCart(first))
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries the shop's words", arguments: [
        (ProductGridState.results, "appeared phase=loaded"),
        (.loading, "appeared phase=loading"),
        (.sponsored, "appeared phase=loaded"),
        (.outOfStock, "appeared phase=loaded"),
        (.noResults, "appeared phase=empty"),
        (.failed, "appeared phase=failed"),
        (.offline, "appeared phase=offline")
    ])
    func states(state: ProductGridState, appeared: String) {
        let entries = PageChecks.entries(of: ProductGridPage(state: state))
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords)
    }

    @Test("At the largest text size the cards stack in one column, so each keeps its width")
    func largestText() {
        let entries = PageChecks.entries(of: ProductGridPage(state: .results), textSize: .accessibility5)
        #expect(PageChecks.written(entries, in: GridTemplateEvents.category).contains(
            LogCoverageTests.Written(.debug, "columns count=1")
        ))
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: ProductGridState.allCases
    )
    func draws(state: ProductGridState) throws {
        // The template frame sizes its placeholder to the placeholder's own height, so the grid's three rows of
        // placeholder cards reach below a phone's screen. Once the frame keeps its placeholder to the screen, this
        // fails: then delete the known issue and run the check directly.
        try withKnownIssue("The grid's loading placeholder reaches below a phone's screen") {
            try PageChecks.expectDraws(ProductGridPage(state: state))
        } when: {
            state == .loading
        } matching: { issue in
            String(describing: issue).contains("isVisible(outside:")
        }
    }

    @Test("The grid is drawn in its template's frame, a container for VoiceOver")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ProductGridPage(state: .results).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }
}
