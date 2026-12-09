import Testing
@testable import NamusKitPurchases

/// Products a marketplace loaded carry the storefront they were loaded in, so one from another storefront is loaded
/// again before it's bought, whoever listens for storefront changes.
@Suite("Loaded products")
struct LoadedProductsTests {
    struct Item: Identifiable, Sendable, Equatable {
        let id: String
        let price: Int
    }

    let pass = Item(id: "season.pass", price: 499)

    func expectLoaded(
        _ lookup: LoadedProducts<Item>.Lookup,
        _ expected: Item,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        guard case .loaded(let item) = lookup else {
            Issue.record("Expected the product loaded, got \(lookup)", sourceLocation: sourceLocation)
            return
        }
        #expect(item == expected, sourceLocation: sourceLocation)
    }

    @Test func aProductNeverLoadedIsLoadedFirst() {
        let products = LoadedProducts<Item>()

        guard case .notLoaded = products.lookUp(pass.id, in: "143441") else {
            Issue.record("Expected it not loaded")
            return
        }
    }

    @Test func aProductLoadedInTheCurrentStorefrontIsBoughtAsItIs() {
        var products = LoadedProducts<Item>()
        products.save([pass], loadedIn: "143441")

        expectLoaded(products.lookUp(pass.id, in: "143441"), pass)
    }

    @Test func aProductLoadedInAnotherStorefrontIsLoadedAgain() {
        var products = LoadedProducts<Item>()
        products.save([pass], loadedIn: "143441")

        guard case .loadedInAnotherStorefront = products.lookUp(pass.id, in: "143467") else {
            Issue.record("Expected it loaded in another storefront")
            return
        }
    }

    @Test func aProductLoadedBeforeTheStorefrontWasKnownIsLoadedAgainOnceItIs() {
        var products = LoadedProducts<Item>()
        products.save([pass], loadedIn: nil)

        expectLoaded(products.lookUp(pass.id, in: nil), pass)
        guard case .loadedInAnotherStorefront = products.lookUp(pass.id, in: "143441") else {
            Issue.record("Expected it loaded in another storefront")
            return
        }
    }

    @Test func loadingAgainReplacesTheProductAndItsStorefront() {
        var products = LoadedProducts<Item>()
        products.save([pass], loadedIn: "143441")
        let priceInIndia = Item(id: pass.id, price: 399)

        products.save([priceInIndia], loadedIn: "143467")

        expectLoaded(products.lookUp(pass.id, in: "143467"), priceInIndia)
    }
}
