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

    /// The words of the listing rows' add button in the shop samples.
    static let addToCart = Text(verbatim: "Add to cart")

    /// What VoiceOver gets from one of the shop samples.
    static func shopReading(of sample: ShopSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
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
        case .shelf:
            // The title a heading with See all; then the cards a group named by the title, with how many it holds,
            // each card read as it reads anywhere.
            .element(ShelfLook.cardsAccessibility(title: Text(verbatim: "Picks for you"), count: 5))
        case .shelfLoading:
            // The title a heading; then the placeholder cards one Loading element.
            .element(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
        case .shelfFailed:
            // The title a heading; then the app's line and Try Again, which the system reads as words and a button.
            .element(SectionHeaderLook.titleAccessibility)
        case .storedBalanceRow:
            // One toggle, read by the balance's name and all its lines, selected while it's on.
            .element(SelectionMarkToggleLook.accessibility(isOn: true))
        case .storedBalanceRowUnavailable:
            // One toggle, its lines read as its label and the app's reason as its value.
            .element(
                StoredBalanceRowLook.accessibility(
                    reason: Text(verbatim: "Can't be used with pay on delivery"),
                    isUpdating: false
                )
            )
        case .railSplit:
            // The rail first, each entry a button with its place, the chosen one selected; then the pane's parts.
            .element(RailSplitLook.entryAccessibility(index: 0, count: 4, isChosen: true))
        case .listingRow:
            // One button, read by the offer's words in order, that opens the provider and offers the app's add.
            .element(ListingRowLook.accessibility(addTitle: Self.addToCart, canAdd: true, isAdding: false))
        case .listingRowOutOfStock:
            // One button that opens the provider, with no add to offer.
            .element(ListingRowLook.accessibility(addTitle: Self.addToCart, canAdd: false, isAdding: false))
        }
    }
}
