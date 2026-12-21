import SwiftUI

/// The kit's words for lists and what they hold: "Show all", which reveals the items a list hides at first; "See
/// all", which opens every item of a row on a screen of their own; "12 items", how many a collection or a row
/// holds; and "Applied", an offer or a code in use on an order, as a list of offers and a coupon field say it. Each
/// is declared here once, so it keeps one entry in the kit's catalogue.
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

    /// "See all": the button beside a row's heading that opens every item of the row on a screen of their own, as a
    /// row of photos and a shelf of cards say it.
    static var seeAll: LocalizedStringResource {
        LocalizedStringResource(
            "See all",
            bundle: #bundle,
            comment: """
                The button beside the heading of a row that shows some of its items, which opens all of them on a \
                screen of their own: a row of photos and videos, such as a conversation's "Media, links and docs" or a \
                profile's photos, or a row of cards that scrolls sideways, such as recommendations or deals.
                """
        )
    }

    /// "12 items": how many things a collection or a shelf of cards holds, in the form the language gives that number;
    /// "0 items" for a count below none, which nothing holds.
    static func items(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(count, 0)) items",
            bundle: #bundle,
            comment: """
                How many things something holds, such as 12 items: under the name of a collection of saved things, \
                such as a wishlist or a shortlist; and VoiceOver's value for a titled row of cards that scrolls \
                sideways, such as recommendations. The one form is for a single item.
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
