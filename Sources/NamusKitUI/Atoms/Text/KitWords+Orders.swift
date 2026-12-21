import SwiftUI

/// The kit's words for what an order holds: "Apply" and "Remove", which put an offer or a code on an order and take it
/// off again, as a coupon field and a list of offers say them, and "Quantity", how many of an item, as a quantity
/// stepper and a cart row's summary say it. Each is declared here once, so it keeps one entry in the kit's catalogue.
extension KitWords {
    /// "Apply": the button that puts an offer or a typed code on the order.
    static var apply: LocalizedStringResource {
        LocalizedStringResource(
            "Apply",
            bundle: #bundle,
            comment: "The button beside a coupon code field that checks the code and takes its discount off the order."
        )
    }

    /// "Remove", keyed as the coupon field's: the button that takes an offer or a code, and its discount, off the
    /// order. The English alone is used in other senses elsewhere, such as taking a line out of a cart
    /// (``removeLine``).
    static var removeOffer: LocalizedStringResource {
        LocalizedStringResource(
            "coupon-field.remove",
            defaultValue: "Remove",
            bundle: #bundle,
            comment: "The button beside an applied coupon code that takes the code, and its discount, off the order."
        )
    }

    /// "Quantity": how many of an item, as a quantity stepper's number is named and a line of an order's summary says
    /// it.
    static var quantity: LocalizedStringResource {
        LocalizedStringResource(
            "Quantity",
            bundle: #bundle,
            comment: "VoiceOver's name for the number of items in a stepper with minus and plus buttons, as in a cart."
        )
    }
}
