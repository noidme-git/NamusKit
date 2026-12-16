import Foundation
import SwiftUI

/// A made-up shop for the shop's pages: twenty-four products, the filters and orders they're found by, a cart's
/// lines, addresses to deliver to and ways to pay. Plain values, priced in rupees; every name in it is invented, and
/// no brand, person or place in it is anyone's.
enum SampleShop {
    /// The currency every price is in: Indian rupees.
    static let currency = "INR"

    /// Monday, 30 November 2026, 00:53 UTC: the moment the pages are shown at, so their dates draw the same each time.
    static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    /// `amount` in rupees.
    static func rupees(_ amount: Decimal) -> Price {
        Price(amount: amount, currencyCode: currency)
    }

    /// `amount` in rupees, written as `locale` writes money, for the pages' own sentences.
    static func money(_ amount: Decimal, in locale: Locale) -> String {
        amount.formatted(.currency(code: currency).locale(locale))
    }

    /// `amount` in rupees as a fact's value, formatted where it's drawn, in the reader's locale.
    static func amount(_ amount: Decimal) -> Text {
        Text(amount, format: .currency(code: currency))
    }

    // MARK: Products

    /// Every product, in the order the shop ranks them.
    static let products: [SampleProduct] = [
        SampleProduct(id: "p01", name: "Cotton kurta", colour: .indigo, price: 899, mrp: 1_299, rating: 4.4,
                      ratings: 1_204),
        SampleProduct(id: "p02", name: "Linen shirt", colour: .olive, price: 1_199, mrp: 1_499, rating: 4.2,
                      ratings: 862),
        SampleProduct(id: "p03", name: "Canvas tote", colour: .rust, price: 449, mrp: 599, rating: 4.5,
                      ratings: 2_310),
        SampleProduct(id: "p04", name: "Wool scarf", colour: .charcoal, price: 699, mrp: 999, rating: 4.1,
                      ratings: 318),
        SampleProduct(id: "p05", name: "Denim jacket", colour: .indigo, price: 2_199, mrp: 2_999, rating: 4.3,
                      ratings: 544),
        SampleProduct(id: "p06", name: "Cotton socks, pack of three", colour: .charcoal, price: 299, mrp: 399,
                      rating: 4.0, ratings: 1_780),
        SampleProduct(id: "p07", name: "Steel water bottle", colour: .olive, price: 549, mrp: 799, rating: 4.6,
                      ratings: 3_021),
        SampleProduct(id: "p08", name: "Ceramic mug", colour: .rust, price: 349, mrp: 349, rating: 4.4,
                      ratings: 967),
        SampleProduct(id: "p09", name: "Bamboo lunch box", colour: .olive, price: 649, mrp: 899, rating: 3.9,
                      ratings: 211),
        SampleProduct(id: "p10", name: "Cotton bedsheet", colour: .indigo, price: 1_499, mrp: 2_199, rating: 4.2,
                      ratings: 1_405),
        SampleProduct(id: "p11", name: "Jute doormat", colour: .rust, price: 399, mrp: 499, rating: 4.1,
                      ratings: 733),
        SampleProduct(id: "p12", name: "Knitted cushion cover", colour: .charcoal, price: 499, mrp: 699, rating: 4.3,
                      ratings: 402),
        SampleProduct(id: "p13", name: "Running shoes", colour: .charcoal, price: 2_899, mrp: 3_999, rating: 4.5,
                      ratings: 2_876),
        SampleProduct(id: "p14", name: "Canvas sneakers", colour: .indigo, price: 1_599, mrp: 1_999, rating: 4.1,
                      ratings: 1_123),
        SampleProduct(id: "p15", name: "Leather wallet", colour: .rust, price: 899, mrp: 1_299, rating: 4.4,
                      ratings: 654),
        SampleProduct(id: "p16", name: "Cotton cap", colour: .olive, price: 349, mrp: 499, rating: 3.8,
                      ratings: 190),
        SampleProduct(id: "p17", name: "Silk stole", colour: .rust, price: 1_299, mrp: 1_799, rating: 4.6,
                      ratings: 287),
        SampleProduct(id: "p18", name: "Track pants", colour: .charcoal, price: 999, mrp: 1_299, rating: 4.0,
                      ratings: 938),
        SampleProduct(id: "p19", name: "Printed saree", colour: .indigo, price: 2_499, mrp: 3_499, rating: 4.5,
                      ratings: 612),
        SampleProduct(id: "p20", name: "Cotton towel set", colour: .olive, price: 799, mrp: 1_099, rating: 4.2,
                      ratings: 1_544),
        SampleProduct(id: "p21", name: "Copper tumbler", colour: .rust, price: 599, mrp: 799, rating: 4.3,
                      ratings: 845),
        SampleProduct(id: "p22", name: "Rain jacket", colour: .olive, price: 1_899, mrp: 2_499, rating: 4.1,
                      ratings: 376),
        SampleProduct(id: "p23", name: "Laptop sleeve", colour: .charcoal, price: 799, mrp: 999, rating: 4.4,
                      ratings: 529),
        SampleProduct(id: "p24", name: "Yoga mat", colour: .indigo, price: 1_099, mrp: 1_499, rating: 4.6,
                      ratings: 1_987)
    ]

    /// The product with the identifier `id`.
    static func product(_ id: String) -> SampleProduct {
        products.first { $0.id == id } ?? products[0]
    }

    /// The product its page shows by default: a kurta, below its MRP.
    static var featured: SampleProduct {
        product("p01")
    }

    // MARK: Filters and order

    /// The colours products come in.
    static let colourFacet = FilterFacet(
        id: "colour",
        title: Text(verbatim: "Colour"),
        kind: .options(
            SampleColour.allCases.map { FilterFacet.Option(id: $0.rawValue, title: Text(verbatim: $0.title)) },
            allowsMultiple: true
        )
    )
    /// A span of prices, in steps of ₹100.
    static let priceFacet = FilterFacet(
        id: "price",
        title: Text(verbatim: "Price"),
        kind: .range(0...5_000, step: 100, format: .currency(code: currency))
    )
    /// A least rating.
    static let ratingFacet = FilterFacet(id: "rating", title: Text(verbatim: "Customer rating"), kind: .minimumRating())
    /// Every filter, in the order the bar shows them.
    static let facets = [colourFacet, priceFacet, ratingFacet]

    /// The orders products can be sorted in, for the sort menu.
    static let sortOptions = SampleSort.allCases.map {
        SortMenu.Option(id: $0.rawValue, title: Text(verbatim: $0.title))
    }

    /// Whether `product` is one `selection` lets through.
    static func matches(_ product: SampleProduct, _ selection: FilterSelection) -> Bool {
        if case .options(let colours)? = selection.choice(for: colourFacet), !colours.isEmpty,
           !colours.contains(product.colour.rawValue) {
            return false
        }
        if case .range(let span)? = selection.choice(for: priceFacet), !span.contains(product.price) {
            return false
        }
        if case .minimumRating(let least)? = selection.choice(for: ratingFacet), product.rating < Double(least) {
            return false
        }
        return true
    }

    /// `products` in the order `sort` names: by relevance, the shop's own order with paid placements first.
    static func sorted(_ products: [SampleProduct], by sort: SampleSort) -> [SampleProduct] {
        switch sort {
        case .relevance:
            products.filter(\.isSponsored) + products.filter { !$0.isSponsored }
        case .priceLowToHigh:
            products.sorted { $0.price == $1.price ? $0.id < $1.id : $0.price < $1.price }
        case .priceHighToLow:
            products.sorted { $0.price == $1.price ? $0.id < $1.id : $0.price > $1.price }
        case .rating:
            products.sorted { $0.rating == $1.rating ? $0.id < $1.id : $0.rating > $1.rating }
        }
    }

    // MARK: A product's page

    /// The sizes and colours the featured product comes in; extra large is sold out. The sizes offer a size chart.
    static let variants = [
        VariantDimension(id: "size", title: Text(verbatim: "Size"), options: [
            VariantDimension.Option(id: "s", name: Text(verbatim: "S")),
            VariantDimension.Option(id: "m", name: Text(verbatim: "M")),
            VariantDimension.Option(id: "l", name: Text(verbatim: "L")),
            VariantDimension.Option(id: "xl", name: Text(verbatim: "XL"), stock: .outOfStock)
        ], offersSizeChart: true),
        VariantDimension(id: "colour", title: Text(verbatim: "Colour"), options: [
            VariantDimension.Option(id: "indigo", name: Text(verbatim: "Indigo")),
            VariantDimension.Option(id: "olive", name: Text(verbatim: "Olive"))
        ])
    ]

    /// The featured product's photos and a short video.
    static let gallery = [
        GalleryItem(id: "front", image: ImageReference(id: "front", accessibilityLabel: Text(verbatim: "Front"))),
        GalleryItem(id: "back", image: ImageReference(id: "back", accessibilityLabel: Text(verbatim: "Back"))),
        GalleryItem(id: "detail", image: ImageReference(id: "detail", accessibilityLabel: Text(verbatim: "Collar"))),
        GalleryItem(id: "worn", image: ImageReference(id: "worn"), kind: .video(length: .seconds(18)))
    ]

    /// What the product is made of and how to care for it.
    static let details = [
        Fact(id: "fabric", label: Text(verbatim: "Fabric"), value: .shown(Text(verbatim: "Cotton"))),
        Fact(id: "fit", label: Text(verbatim: "Fit"), value: .shown(Text(verbatim: "Straight"))),
        Fact(id: "sleeve", label: Text(verbatim: "Sleeves"), value: .shown(Text(verbatim: "Three-quarter"))),
        Fact(id: "care", label: Text(verbatim: "Care"), value: .shown(Text(verbatim: "Machine wash cold")))
    ]

    /// What an Indian listing must declare about `product`: its MRP, inclusive of taxes; its net quantity; its unit
    /// sale price; its country of origin; who made or imported it; and where to reach customer care.
    static func declarations(of product: SampleProduct) -> [Fact] {
        [
            Fact(id: "mrp", label: Text(verbatim: "MRP, inclusive of all taxes"), value: .shown(amount(product.mrp))),
            Fact(id: "netQuantity", label: Text(verbatim: "Net quantity"), value: .shown(Text(verbatim: "1 piece"))),
            Fact(id: "unitPrice", label: Text(verbatim: "Unit sale price"), value: .shown(amount(product.price))),
            Fact(id: "origin", label: Text(verbatim: "Country of origin"), value: .shown(Text(verbatim: "India"))),
            Fact(id: "maker", label: Text(verbatim: "Made by"),
                 value: .shown(Text(verbatim: "Sample Textiles, Unit 4, Weavers' Estate"))),
            Fact(id: "customerCare", label: Text(verbatim: "Customer care"),
                 value: .shown(Text(verbatim: "help@example.com")))
        ]
    }

    /// What buyers rated the featured product, out of five.
    static let ratings = RatingSummary(average: 4.4, count: 1_204, distribution: [5: 702, 4: 288, 3: 121, 2: 46, 1: 47])

    /// Three buyers' reviews of the featured product.
    static let reviews = [
        ReviewSummary(
            id: "r1",
            rating: 5,
            title: Text(verbatim: "Soft and true to size"),
            body: Text(verbatim: "Washed it twice and the colour held. The cotton is light enough for summer."),
            author: Text(verbatim: "A buyer in Pune"),
            date: moment.addingTimeInterval(-6 * 86_400),
            verification: .purchase,
            helpfulCount: 41
        ),
        ReviewSummary(
            id: "r2",
            rating: 4,
            title: Text(verbatim: "Good, a little long"),
            body: Text(verbatim: "Nice fabric. I'm short, so it fell below the knee."),
            author: Text(verbatim: "A buyer in Kochi"),
            date: moment.addingTimeInterval(-19 * 86_400),
            verification: .purchase,
            helpfulCount: 12
        ),
        ReviewSummary(
            id: "r3",
            rating: 5,
            body: Text(verbatim: "Bought two more for my sisters."),
            author: Text(verbatim: "A buyer in Indore"),
            date: moment.addingTimeInterval(-33 * 86_400),
            helpfulCount: 3
        )
    ]

    // MARK: Delivery

    /// Whether `code` reads as an Indian postal code: six digits, the first not a zero.
    static func isPostalCode(_ code: String) -> Bool {
        code.count == 6 && code.allSatisfy(\.isASCII) && code.allSatisfy(\.isNumber) && code.first != "0"
    }

    /// Whether the shop delivers to `code`: in the sample, to codes in the west and south, starting 4 or 5.
    static func delivers(to code: String) -> Bool {
        isPostalCode(code) && (code.hasPrefix("4") || code.hasPrefix("5"))
    }

    /// When an order reaches `code`, and whether it can be paid for at the door.
    static func estimate(for code: String) -> DeliveryEstimate {
        guard delivers(to: code) else {
            return DeliveryEstimate(
                isDeliverable: false,
                notes: [Text(verbatim: "This seller doesn't deliver to this postal code yet.")]
            )
        }
        let day: TimeInterval = 86_400
        return DeliveryEstimate(
            isDeliverable: true,
            arrival: moment.addingTimeInterval(2 * day)...moment.addingTimeInterval(4 * day),
            acceptsPaymentOnDelivery: true
        )
    }

    /// Where the shop's customer has orders delivered: home, the default; work; and a relative far from the shop's
    /// reach.
    static let addresses = [
        PostalAddress(
            id: "home",
            label: "Home",
            recipientName: "Meera",
            phoneNumber: "+91 90000 00001",
            lines: ["Flat 12, Sunrise Enclave", "Lake View Road"],
            locality: "Lakeside Layout",
            city: "Bengaluru",
            region: "Karnataka",
            postalCode: "560034",
            countryCode: "IN",
            isDefault: true
        ),
        PostalAddress(
            id: "work",
            label: "Work",
            recipientName: "Meera",
            phoneNumber: "+91 90000 00001",
            lines: ["Third floor, Orchid Towers", "Ring Road"],
            locality: "Tech Park Area",
            city: "Pune",
            region: "Maharashtra",
            postalCode: "411014",
            countryCode: "IN"
        ),
        PostalAddress(
            id: "family",
            label: "Family",
            recipientName: "Ravi",
            phoneNumber: "+91 90000 00002",
            lines: ["House 4, Temple Street"],
            locality: "Old Town",
            city: "Port Blair",
            region: "Andaman and Nicobar Islands",
            postalCode: "744101",
            countryCode: "IN"
        )
    ]

    // MARK: Cart and checkout

    /// The code the cart's coupon field takes.
    static let couponCode = "SAVE100"

    /// The order number an outcome shows.
    static let orderNumber = "SO-4821-7730"

    /// The ways to pay: paying on delivery costs a fee, which its row and the summary show.
    static let paymentMethods = [
        SamplePaymentMethod(id: "upi", title: "UPI", detail: "Pay from any UPI app"),
        SamplePaymentMethod(id: "card", title: "Credit or debit card", detail: "Cards issued in India"),
        SamplePaymentMethod(id: "netBanking", title: "Net banking", detail: "From your bank's site"),
        SamplePaymentMethod(id: "payOnDelivery", title: "Pay on delivery", detail: "Cash or UPI at your door", fee: 20)
    ]
}
