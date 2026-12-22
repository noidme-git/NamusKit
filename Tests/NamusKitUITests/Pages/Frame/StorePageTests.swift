import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A store's page: Follow and the followers it counts, the store's items on shelves and in a grid, its categories,
/// its reviews, an empty store, what it writes, and its drawing in both directions.
@MainActor
struct StorePageTests {
    typealias Written = LogCoverageTests.Written

    @Test("Follow turns to Following and back, and the followers count follows it")
    func follow() {
        var store = Store(.notFollowing)
        #expect(!store.isFollowing)
        #expect(store.followTitle == "Follow")
        let followers = store.followers
        store.toggleFollow()
        #expect(store.isFollowing)
        #expect(store.followTitle == "Following")
        #expect(store.followers == followers + 1)
        store.toggleFollow()
        #expect(store.followers == followers)
        #expect(Store(.following).isFollowing)
    }

    @Test("Items: best sellers by how many rated them, the newest listed first, and every item in the grid")
    func items() {
        let store = Store(.notFollowing)
        #expect(store.products.map(\.id) == ["p01", "p02", "p03", "p04", "p05", "p15", "p16"])
        #expect(store.bestSellers.map(\.id).count == Store.shelfSize)
        #expect(store.bestSellers.map(\.ratings) == store.bestSellers.map(\.ratings).sorted(by: >))
        #expect(store.newArrivals.map(\.id) == ["p16", "p15", "p05", "p04"])
        #expect(store.shown.count == store.products.count)
    }

    @Test("Its categories are the aisles it sells in, each with how many items; one chosen shows only its items")
    func categories() {
        var store = Store(.notFollowing)
        #expect(store.categories.map(\.aisle.id) == ["clothing", "accessories"])
        #expect(store.categories.map(\.count) == [3, 4])
        store.choose(SampleShop.aisle("accessories"))
        #expect(store.section == .items)
        #expect(store.shown.map(\.id) == ["p03", "p04", "p15", "p16"])
        store.choose(nil)
        #expect(store.shown.count == 7)
    }

    @Test("The reviews tab shows what buyers rated the store and its first reviews")
    func reviews() {
        let store = Store(.reviews)
        #expect(store.section == .reviews)
        #expect(store.ratings.count > 0)
        #expect(store.reviews.count == 3)
        #expect(Store(.notFollowing).section == .items)
    }

    @Test("A rating chosen shows only the reviews that gave it; none chosen shows them all")
    func ratingFilter() {
        var store = Store(.reviews)
        store.ratingFilter = 5
        #expect(!store.shownReviews.isEmpty)
        #expect(store.shownReviews.allSatisfy { $0.rating == 5 })
        store.ratingFilter = 1
        #expect(store.shownReviews.isEmpty)
        store.ratingFilter = nil
        #expect(store.shownReviews == store.reviews)
    }

    @Test("An empty store has no items, categories or reviews, so each tab says so")
    func empty() {
        let store = Store(.empty)
        #expect(store.products.isEmpty)
        #expect(store.categories.isEmpty)
        #expect(store.reviews.isEmpty)
        #expect(store.ratings.count == 0)
    }

    @Test(
        "Each state is drawn in the tabbed template, and nothing written carries the shop's words",
        arguments: StoreState.allCases
    )
    func states(state: StoreState) {
        let entries = PageChecks.entries(of: NavigationStack { StorePage(state: state) })
        let written = PageChecks.written(entries, in: TabbedTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.shopWords + [Store.name])
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: StoreState.allCases)
    func draws(state: StoreState) throws {
        try PageChecks.expectDraws(StorePage(state: state))
    }
}
