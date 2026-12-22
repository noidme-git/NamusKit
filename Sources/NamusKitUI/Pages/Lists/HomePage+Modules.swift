import SwiftUI

/// One of the shop's offers in the home's hero: what it's for, which VoiceOver reads, and the landing it opens.
struct HomeBanner: Identifiable, Equatable {
    /// The width of a banner's art for each point of its height, as the shop draws its banners.
    static let aspectRatio: CGFloat = 2

    /// The banner's identifier.
    let id: String
    /// What it's for, as its art says it.
    let title: String
    /// The landing it opens.
    let landing: LandingState

    /// Its art, named by what it's for.
    var image: ImageReference {
        ImageReference(id: "banner-\(id)", accessibilityLabel: Text(verbatim: title))
    }
}

/// One group of the shop's offers on the home's shelf of them, at its place in the row.
struct HomeOffer: Identifiable, Equatable {
    /// The group's identifier.
    let id: String
    /// Its place in the row, from 0.
    let index: Int
    /// What the offers are.
    let title: String
    /// The best of them, in a line.
    let headline: String
    /// How many there are.
    let detail: String
    /// The symbol before the title.
    let systemImage: String
}

extension HomeFeed {
    /// The hero's offers, each opening its landing: the sale on now, the new season's fashion, and what's new.
    static let banners = [
        HomeBanner(id: "winter-sale", title: "Winter Sale: up to 40% off", landing: .saleLive),
        HomeBanner(id: "fashion", title: "Fashion for the new season", landing: .category),
        HomeBanner(id: "new", title: "New arrivals", landing: .emptyCategory)
    ]

    /// The shop's groups of offers, each on a tile of the offers' shelf.
    static let offers = [
        HomeOffer(
            id: "bank",
            index: 0,
            title: "Bank offers",
            headline: "10% off with select credit cards",
            detail: "3 offers",
            systemImage: "creditcard"
        ),
        HomeOffer(
            id: "delivery",
            index: 1,
            title: "Free delivery",
            headline: "On orders over ₹499",
            detail: "1 offer",
            systemImage: "shippingbox"
        ),
        HomeOffer(
            id: "coupons",
            index: 2,
            title: "Coupons",
            headline: "Up to ₹200 off your first order",
            detail: "2 offers",
            systemImage: "ticket"
        )
    ]
}

/// One of the home's modules, as its kind says: the hero, the request to sign in, or a shelf.
struct HomeModuleView: View {
    let module: HomeModule
    @Binding var feed: HomeFeed
    @Binding var hero: Int
    let open: (HomeDestination) -> Void
    let showOffers: () -> Void

    var body: some View {
        switch module {
        case .hero:
            Carousel(
                Text(verbatim: "Offers"),
                HomeFeed.banners,
                selection: $hero,
                autoAdvance: HomeFeed.heroInterval
            ) { banner in
                Button {
                    open(.landing(banner.landing))
                } label: {
                    LoadedImage(banner.image)
                        .aspectRatio(HomeBanner.aspectRatio, contentMode: .fit)
                }
                .buttonStyle(.cardSurface)
            }
        case .signIn:
            Banner(
                Text(verbatim: "Sign in for your orders and picks"),
                message: Text(verbatim: "See what you viewed and bought before, on every device."),
                systemImage: "person.crop.circle"
            ) {
                Button(String("Sign In")) {
                    open(.signIn)
                }
            }
        case .keepShopping:
            Shelf(Text(verbatim: "Keep Shopping For"), items: feed.keepShopping) { product in
                ProductCard(product.summary, onOpen: { open(.product(product.id)) })
                    .productCardStyle(.compact)
            } onSeeAll: {
                open(.history)
            }
        case .aisles:
            Shelf(Text(verbatim: "Shop by Aisle"), items: SampleShop.aisles) { aisle in
                CategoryTile(Text(verbatim: aisle.name), image: aisle.image) {
                    open(.aisle(aisle.id))
                }
            }
        case .offers:
            Shelf(Text(verbatim: "Offers for You"), items: HomeFeed.offers) { offer in
                PromotionTile(
                    Text(verbatim: offer.title),
                    headline: Text(verbatim: offer.headline),
                    detail: Text(verbatim: offer.detail),
                    systemImage: offer.systemImage,
                    index: offer.index,
                    action: showOffers
                )
            }
        case .buyAgain:
            Shelf(Text(verbatim: "Buy Again"), items: feed.buyAgain) { product in
                ProductCard(
                    product.summary,
                    isInCart: feed.isInCart(product.id),
                    onAdd: { feed.add(product.id) },
                    onOpen: { open(.product(product.id)) }
                )
                .productCardStyle(.compact)
            }
        }
    }
}
