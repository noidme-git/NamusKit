import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A person's saved lists: the lists, one private and one shared, a price drop drawn as a saved cart line whose Move to
/// Cart moves it to the cart, a product taken out of a list, who sees a list in the reader's language, a list shared
/// with people, nothing saved, what it writes, and its drawing in both directions.
@MainActor
struct WishlistPageTests {
    /// The words no entry may carry: the shop's, the lists' names, and the names of the people they're shared with.
    private static var privateWords: [String] {
        PageChecks.shopWords + Wishlists(.lists).lists.map(\.name) + Wishlists.friends.map(\.name)
    }

    @Test("The lists show as they were made, the newest first; with none, the page says nothing is saved")
    func lists() {
        let lists = Wishlists(.lists)
        #expect(lists.lists.map(\.name) == ["Wishlist", "Gift ideas", "Home refresh"])
        #expect(lists.lists.map(\.isShared) == [false, true, false])
        #expect(lists.phase == .loaded)
        #expect(Wishlists(.empty).lists.isEmpty)
        #expect(Wishlists(.empty).phase == .empty)
    }

    @Test("The private and shared states each open one list: the private one nobody else sees, the shared one two")
    func openedLists() throws {
        let opened = try #require(Wishlists(.privateList).opened)
        #expect(opened.name == "Wishlist")
        #expect(opened.sharedWith.isEmpty)
        let shared = try #require(Wishlists(.sharedList).opened)
        #expect(shared.name == "Gift ideas")
        #expect(shared.sharedWith == ["asha", "ravi"])
        #expect(Wishlists(.lists).opened == nil)
    }

    @Test("A product whose price dropped since it was saved shows as a saved line with the price it was saved at")
    func priceDrops() throws {
        let list = try #require(Wishlists(.privateList).opened)
        #expect(list.productIDs == ["p13", "p05", "p01", "p24", "p17", "p03"])
        #expect(list.priceDrop(of: "p13")?.previousPrice == 3_199)
        #expect(list.priceDrop(of: "p05")?.previousPrice == 2_499)
        #expect(list.priceDrop(of: "p01") == nil, "a product saved at its price now shows as a card")
    }

    @Test("Taking a product out of a list, by its card's heart or its line's Remove, leaves the rest in order")
    func remove() throws {
        var wishlists = Wishlists(.privateList)
        wishlists.remove("p05", from: "wishlist")
        let list = try #require(wishlists.opened)
        #expect(list.productIDs == ["p13", "p01", "p24", "p17", "p03"])
        #expect(list.priceDrop(of: "p05") == nil)
    }

    @Test("Move to Cart takes a product out of its list into the cart, once, and the rest keep their order")
    func moveToCart() throws {
        var wishlists = Wishlists(.privateList)
        #expect(wishlists.cart.isEmpty)
        wishlists.moveToCart("p13", from: "wishlist")
        wishlists.moveToCart("p05", from: "wishlist")
        #expect(try #require(wishlists.opened).productIDs == ["p01", "p24", "p17", "p03"])
        #expect(wishlists.cart == ["p13", "p05"])
        wishlists.moveToCart("p13", from: "wishlist")
        #expect(wishlists.cart == ["p13", "p05"], "a product no longer in the list isn't moved again")
    }

    @Test(
        "A product whose price dropped draws as a saved cart line, which says its price fell; the others draw as cards",
        arguments: zip([WishlistState.privateList, .sharedList, .lists], [2, 1, 0])
    )
    func priceDropLines(state: WishlistState, lines: Int) {
        let log = ComponentLog()
        let applied = AppliedAccessibilityReading.values(
            in: NavigationStack { WishlistPage(state: state) }
                .frame(width: PhoneScreen.width, height: PhoneScreen.wholeHeight)
                .log(log.log)
        )
        #expect(applied.count { $0 == CartRowLook.wordsAccessibility } == lines, "a cart line's words, one for each")
        let shown = log.sink.entries.filter { $0.category == CartRowEvents.category }
        #expect(shown.count { $0.message.hasPrefix("priceChangedShown") } == lines)
    }

    @Test("Who sees a shared list is said in the reader's language, its names joined as that language joins a list")
    func audience() throws {
        let shared = try #require(Wishlists(.sharedList).opened)
        #expect(shared.audience(in: Locale(identifier: "en")) == "Shared with Asha Rao and Ravi Kumar")
        #expect(shared.audience(in: Locale(identifier: "hi")) == "Shared with Asha Rao और Ravi Kumar")
        let own = try #require(Wishlists(.privateList).opened)
        #expect(own.audience(in: Locale(identifier: "hi")) == "Only you can see this list")
    }

    @Test("Sharing a list marks it shared and writes how many people, never whom; sharing with no one does nothing")
    func share() throws {
        let log = ComponentLog()
        var wishlists = Wishlists(.privateList)
        WishlistPage.share(&wishlists, list: "wishlist", with: [], events: PageEvents(log: log.log))
        #expect(try #require(wishlists.opened).sharedWith.isEmpty)
        WishlistPage.share(&wishlists, list: "wishlist", with: ["kiran", "nisha"], events: PageEvents(log: log.log))
        #expect(try #require(wishlists.opened).sharedWith == ["kiran", "nisha"])
        #expect(log.written == [Written(.info, "listShared count=2")])
        PageChecks.expectNothingPrivate(in: log.sink.entries, hiding: Self.privateWords + ["kiran", "nisha"])
    }

    @Test(
        "Each state is drawn in the grid template, and nothing written carries the shop's or the people's words",
        arguments: WishlistState.allCases
    )
    func states(state: WishlistState) {
        let entries = PageChecks.entries(of: NavigationStack { WishlistPage(state: state) })
        let written = PageChecks.written(entries, in: GridTemplateEvents.category)
        let phase = state == .empty ? "empty" : "loaded"
        #expect(written.first == Written(.notice, "appeared phase=\(phase)"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.privateWords)
    }

    @Test("Each state draws inside a phone's screen, in both directions", arguments: WishlistState.allCases)
    func draws(state: WishlistState) throws {
        try PhoneScreen.expectDraws(WishlistPage(state: state))
    }
}
