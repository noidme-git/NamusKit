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

    /// What VoiceOver gets from one of the shop samples.
    static func shopReading(of sample: ShopSample) -> Reading {
        switch sample {
        case .promotionList:
            // The title a heading with Show all; each offer one element, then its code's copy button, then View terms.
            .element(PromotionListLook.offerAccessibility)
        case .slotPicker:
            // The days a group named by the title, then the shown day's windows a group named by the day: toggles.
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Delivery slot")))
        case .questionAnswerRow:
            // The question and its day one heading; then the answer, the badge, the count, Helpful and the buttons.
            .element(QuestionAnswerRowLook.questionAccessibility)
        case .installmentPlanPicker:
            // A choice group named by the title; each plan one button, read whole, selected while it's chosen.
            .element(ChoiceGroupLook.accessibility(title: Text(verbatim: "Pay in installments")))
        case .categoryTile:
            // Each tile one button read by its title; the first selected, as the category shown.
            .element(CategoryTileLook.accessibility(isSelected: true))
        case .collectionCard:
            // Each card one button read by its words, its covers hidden; Share a button of its own.
            .element(CollectionCardLook.cardAccessibility)
        case .cartRowSummary:
            // One element of words, its quantity and its issue among them; nothing to do.
            .element(CartRowLook.wordsAccessibility)
        case .cartRowExtras:
            // A group, as in the cart: the words; the extra and its Remove; the stepper, its limit, and each button.
            .control(
                name: CartRowLook.removeAddOnAccessibility(
                    CartLine.AddOn(id: "install", title: Text(verbatim: "Installation"), price: nil, isAttached: true),
                    isRemoving: false
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        }
    }
}
