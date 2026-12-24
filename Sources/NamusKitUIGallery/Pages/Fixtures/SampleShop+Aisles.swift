import NamusKitUI
import SwiftUI

extension SampleShop {
    /// An aisle of the shop: its name and the products found in it.
    struct Aisle: Sendable, Hashable, Identifiable {
        /// The aisle's identifier.
        let id: String
        /// What it's called.
        let name: String
        /// The identifiers of the products found in it.
        let productIDs: [String]

        /// The products found in it, in the order the shop ranks them.
        var products: [SampleProduct] {
            SampleShop.products.filter { productIDs.contains($0.id) }
        }

        /// Its picture, as its tile shows it.
        var image: ImageReference {
            ImageReference(id: "aisle-\(id)", accessibilityLabel: Text(verbatim: name))
        }
    }

    /// The shop's aisles, in the order its pages list them. Each product is found in one.
    static let aisles = [
        Aisle(id: "clothing", name: "Clothing", productIDs: ["p01", "p02", "p05", "p06", "p18", "p19", "p22"]),
        Aisle(id: "accessories", name: "Accessories", productIDs: ["p03", "p04", "p15", "p16", "p17", "p23"]),
        Aisle(id: "home", name: "Home", productIDs: ["p07", "p08", "p09", "p10", "p11", "p12", "p20", "p21"]),
        Aisle(id: "footwear", name: "Footwear", productIDs: ["p13", "p14"]),
        Aisle(id: "fitness", name: "Fitness", productIDs: ["p24"])
    ]

    /// The aisle with the identifier `id`.
    static func aisle(_ id: String) -> Aisle {
        aisles.first { $0.id == id } ?? aisles[0]
    }

    /// The aisle the product `productID` is found in; nil for a product the shop doesn't sell.
    static func aisle(of productID: String) -> Aisle? {
        aisles.first { $0.productIDs.contains(productID) }
    }

    /// Products like `product`, as its page recommends them: the others in its aisle, in the order the shop ranks
    /// them; none for a product the shop doesn't sell.
    static func similar(to product: SampleProduct) -> [SampleProduct] {
        (aisle(of: product.id)?.products ?? []).filter { $0.id != product.id }
    }
}
