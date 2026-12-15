import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from a product's card the gallery draws offering `offers`, saved or not, or with no heart
    /// where `isSaved` is nil: one button, read by its words, with the card's value and actions.
    static func productCard(offers: [ProductCardLook.Action], isSaved: Bool?) -> Reading {
        .control(
            name: ProductCardLook.accessibility(offers: offers, isSaved: isSaved),
            target: ButtonChromeLook.labelAccessibility
        )
    }
}
