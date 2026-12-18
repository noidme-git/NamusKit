import SwiftUI

/// The samples of the components about buying and orders: the offers on an order.
enum ShopSample: String, CaseIterable {
    case promotionList
}

/// One of the shop samples, drawn with the theme above it.
struct ShopSampleView: View {
    let sample: ShopSample

    private static let width: CGFloat = 360

    var body: some View {
        switch sample {
        case .promotionList:
            PromotionList(String("Offers"), promotions: Self.offers)
                .frame(width: Self.width)
        }
    }

    /// A bank card offer in use, a coupon with a code and terms, and a coupon the order isn't big enough for yet, which
    /// shows once a person shows all.
    static let offers = [
        Promotion(
            id: "bank",
            title: Text(verbatim: "10% off with select bank cards"),
            detail: Text(verbatim: "Up to ₹1,500 on orders over ₹5,000"),
            status: .applied
        ),
        Promotion(
            id: "first",
            title: Text(verbatim: "₹100 off your first order"),
            code: "FIRST100",
            terms: Text(verbatim: "Valid once for each account, until 31 December.")
        ),
        Promotion(
            id: "save",
            title: Text(verbatim: "₹200 off orders over ₹999"),
            code: "SAVE200",
            status: .ineligible(reason: Text(verbatim: "Add ₹200 more to use this coupon"), progress: 0.8)
        )
    ]
}
