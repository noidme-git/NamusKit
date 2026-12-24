import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from a product's card the gallery draws offering `offers`, saved or not, or with no heart
    /// where `isSaved` is nil, with the cart's `quantity` where it holds one, and the app's `menuItems`: one button,
    /// read by its words, with the card's value and actions.
    static func productCard(
        offers: [ProductCardLook.Action],
        isSaved: Bool?,
        quantity: Int? = nil,
        menuItems: [MenuAction] = []
    ) -> Reading {
        .control(
            name: ProductCardLook.accessibility(
                offers: offers,
                isSaved: isSaved,
                quantity: quantity,
                menuItems: menuItems
            ),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// The words of the listing rows' add button in the display samples.
    static let addToCart = Text(verbatim: "Add to Cart")

    /// What VoiceOver gets from the offer of a listing row the display samples draw for `provider`: one button.
    static func listingOffer(provider: String) -> ViewAccessibility {
        ListingRowLook.offerAccessibility(provider: Text(verbatim: provider))
    }

    /// What VoiceOver gets from a listing row's add button in the display samples: a control named by its words.
    static var listingAdd: Reading {
        .control(
            name: ListingRowLook.addAccessibility(addTitle: addToCart, isAdding: false),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
