import SwiftUI

/// The kit's words for lists and what they hold: "Show all", which reveals the items a list hides at first, and
/// "Applied", an offer or a code in use on an order, as a list of offers and a coupon field say it. Each is declared
/// here once, so it keeps one entry in the kit's catalogue.
extension KitWords {
    /// "Show all": the button above a list that shows the items hidden at first, such as a product's
    /// specifications or the offers on an order.
    static var showAll: LocalizedStringResource {
        LocalizedStringResource(
            "Show all",
            bundle: #bundle,
            comment: """
                The button above a list that shows the items hidden at first: a product's specifications or a \
                profile's facts, or the offers on an order, such as bank discounts and coupons.
                """
        )
    }

    /// "Applied": an offer or a coupon code in use on the order.
    static var applied: LocalizedStringResource {
        LocalizedStringResource(
            "Applied",
            bundle: #bundle,
            comment: """
                An offer or a coupon code in use on the order at checkout: a badge on an offer in a list of offers, \
                and VoiceOver's word after a coupon code applied in its field.
                """
        )
    }
}
