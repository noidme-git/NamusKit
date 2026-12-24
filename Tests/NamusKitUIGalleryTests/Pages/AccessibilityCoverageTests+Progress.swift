import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    // swiftlint:disable function_body_length
    /// What VoiceOver gets from one of the progress samples.
    static func progressReading(of sample: ProgressSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .pageIndicator:
            .control(name: PageIndicatorLook.accessibility(page: 1, count: 5), target: PositionInputLook.target)
        case .pageIndicatorWindowed:
            .control(name: PageIndicatorLook.accessibility(page: 6, count: 12), target: PositionInputLook.target)
        case .pageIndicatorSegments:
            .control(name: PageIndicatorLook.accessibility(page: 1, count: 4), target: PositionInputLook.target)
        case .countdown:
            countdown(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            countdown(secondsLeft: 30 * 60)
        case .countdownEnded:
            countdown(secondsLeft: -60)
        case .stepProgress:
            .element(StepProgressLook.accessibility(
                of: ProgressSampleView.checkout(failing: false)[1],
                at: 1,
                count: 4,
                isButton: false
            ))
        case .stepProgressFailed:
            .element(StepProgressLook.accessibility(
                of: ProgressSampleView.checkout(failing: true)[2],
                at: 2,
                count: 4,
                isButton: false
            ))
        case .statusTimeline:
            .element(StatusTimelineLook.accessibility(
                of: ProgressSampleView.order[1],
                isExpandable: false,
                isExpanded: true
            ))
        case .statusTimelineExpandable:
            .element(StatusTimelineLook.accessibility(
                of: ProgressSampleView.order[1],
                isExpandable: true,
                isExpanded: false
            ))
        case .statusTimelineCollapsed:
            // Show all, then the newest steps reached, each one element, then the step to come.
            .element(StatusTimelineLook.accessibility(
                of: ProgressSampleView.returnHistory[4],
                isExpandable: false,
                isExpanded: true
            ))
        case .shipmentTimeline:
            .element(ShipmentTimelineLook.arrivalAccessibility)
        case .shipmentTimelineDelivered:
            .element(StatusTimelineLook.accessibility)
        case .ongoingBar:
            // The time held at the moment is the button's value.
            ongoingBar("Return to call", time: .running(since: moment.addingTimeInterval(-252), pausedAt: moment))
        case .ongoingBarStop:
            // The stop button reads by its title, as any icon button does.
            ongoingBar("Sharing your location", time: nil)
        case .dealCard, .dealCardUpcoming, .dealCardPriceRange, .dealCardPricePerPeriod, .bidPanel, .bidPanelWon,
             .bidHistory:
            dealReading(of: sample)
        }
    }
    // swiftlint:enable function_body_length

    /// An ongoing bar's button, named by its `title`, which Voice Control answers to, with its `time`, where it has
    /// one, as the value it has at the gallery's moment.
    private static func ongoingBar(_ title: String, time: DurationContent?) -> Reading {
        .control(
            name: OngoingBarLook.accessibility(title: Text(verbatim: title), time: time, now: moment),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    // swiftlint:disable function_body_length
    /// What VoiceOver gets from one of the content samples.
    static func contentReading(of sample: ContentSample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .ratingPicker:
            ratingPicker(title: RatingPickerLook.defaultTitle, rating: 3)
        case .ratingPickerUnset:
            ratingPicker(title: .given(Text("Delivery")), rating: 0)
        case .ratingPickerDisabled:
            ratingPicker(title: RatingPickerLook.defaultTitle, rating: 4)
        case .tagList:
            .element(TagListLook.accessibility(highlightedCount: 2))
        case .tagListPlain:
            .element(TagListLook.accessibility(highlightedCount: 0))
        case .sectionHeader, .sectionHeaderPlain:
            .element(SectionHeaderLook.titleAccessibility)
        case .expandableText:
            .system("The words read themselves, whole, and the button that shows them is a button named by its words")
        case .expandableTextExpanded:
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .factRow, .factRowEmphasized:
            .element(FactRowLook.accessibility)
        case .factRowConcealed:
            .element(ConcealedLook.coverAccessibility(label: Text(ConcealedLook.hidden)))
        case .factList, .factListCollapsed, .productDeclarations:
            .element(FactRowLook.accessibility)
        case .factListLines:
            // Each line one element, its bullet hidden.
            .element(FactListLook.lineAccessibility)
        case .locationLine:
            .control(name: LocationLineLook.accessibility(.set), target: ButtonChromeLook.labelAccessibility)
        case .locationLineStatuses:
            .control(name: LocationLineLook.accessibility(.detecting), target: ButtonChromeLook.labelAccessibility)
        case .disclosureRow, .disclosureRowStyle:
            .control(
                name: DisclosureRowLook.accessibility(isExpanded: false),
                target: ButtonChromeLook.labelAccessibility
            )
        case .disclosureRowExpanded:
            .control(
                name: DisclosureRowLook.accessibility(isExpanded: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .ratingPickerLabels:
            .control(
                name: RatingPickerLook.accessibility(
                    title: RatingPickerLook.defaultTitle,
                    rating: 4,
                    maximum: 5,
                    word: ContentSampleView.ratingWords[3]
                ),
                target: PositionInputLook.target
            )
        case .deliveryPromiseLine, .deliveryPromiseLineCompact, .deliveryPromiseLineUnavailable:
            deliveryPromise
        }
    }
    // swiftlint:enable function_body_length

    /// A delivery promise line: one element, read by its words in the order drawn, whatever it shows; the cut-off's
    /// time reads on focus, never aloud. The words are the sample's that can't deliver: the others' are worked out
    /// from the moment they're drawn.
    static var deliveryPromise: Reading {
        .element(DeliveryPromiseLineLook.accessibility(
            [DeliveryEstimate(
                isDeliverable: false,
                title: Text(verbatim: "Not delivered to 744101"),
                notes: [Text(verbatim: "Try another address")]
            )],
            style: .full,
            cutoffTitle: nil,
            at: DeliveryPromiseLineLook.Moment(
                now: moment,
                calendar: calendar,
                timeZone: utc,
                locale: Locale(identifier: "en_IN")
            )
        ))
    }

    /// A rating picker of five stars named `title` at `rating`: the adjustable element, and the row inside it that
    /// takes the taps.
    static func ratingPicker(title: ViewAccessibility.Words, rating: Int) -> Reading {
        .control(
            name: RatingPickerLook.accessibility(title: title, rating: rating, maximum: 5),
            target: PositionInputLook.target
        )
    }

    // swiftlint:disable cyclomatic_complexity function_body_length
    /// What VoiceOver gets from one of the input samples.
    static func inputReading(of sample: InputSample) -> Reading {
        switch sample {
        case .quantityStepper:
            .element(QuantityStepperLook.valueAccessibility(value: 2, canRemove: true))
        case .quantityStepperAtMinimum:
            .element(QuantityStepperLook.valueAccessibility(value: 1, canRemove: true))
        case .quantityStepperUpdating:
            .element(QuantityStepperLook.valueAccessibility(value: 3, canRemove: false, isUpdating: true))
        case .rangeSlider:
            .element(RangeSliderLook.thumbAccessibility(
                .lower,
                title: Text(verbatim: "Price"),
                value: 1_000,
                format: FloatingPointFormatStyle<Double>.Currency(code: "INR")
            ))
        case .rangeSliderSingle:
            .element(RangeSliderLook.thumbAccessibility(
                .value,
                title: Text(verbatim: "Distance"),
                value: 25,
                format: FloatingPointFormatStyle<Double>.number
            ))
        case .chipGroup:
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Interests")))
        case .chipGroupScrolling:
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Size")))
        case .chipGroupMarked:
            // A marked chip reads its title and count, then the app's words for its mark.
            .element(ChipGroupLook.chipAccessibility(
                isUnavailable: false,
                countedTitle: Text(verbatim: "Camera"),
                mark: Text(verbatim: "Mixed")
            ))
        case .filterToken:
            .control(
                name: IconButton(
                    title: FilterTokenLook.removeName(Text(verbatim: "Red")),
                    otherNames: [FilterTokenLook.otherRemoveName(Text(verbatim: "Red"))],
                    systemImage: FilterTokenLook.removeSymbol,
                    style: .borderless,
                    role: nil
                ) {}.accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        case .sortMenu:
            .element(SortMenuLook.accessibility(chosen: Text(verbatim: "Relevance")))
        case .pollOptionRow:
            poll(PollOption(id: "tea", title: Text(verbatim: "Tea")), share: nil)
        case .pollOptionRowResults:
            poll(PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 4, isChosen: true), share: 0.4)
        case .suggestionChips:
            .control(
                name: SuggestionChipsLook.chipAccessibility(Text(verbatim: InputSampleView.replies[0])),
                target: ButtonChromeLook.labelAccessibility
            )
        case .tabStrip, .tabStripUnderline:
            // Each tab a kit button, read by its title, its count and its place; the second is chosen.
            .control(
                name: TabStripLook.tabAccessibility(
                    title: Text(verbatim: InputSampleView.tabs[1]),
                    count: InputSampleView.newCounts[InputSampleView.tabs[1]],
                    index: 1,
                    of: InputSampleView.tabs.count,
                    isChosen: true
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .holdToConfirmButton:
            .element(HoldToConfirmLook.accessibility(title: Text(verbatim: "Delete account"), isEnabled: true))
        case .choiceGroup, .choiceGroupMultiple:
            .element(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true))
        case .choiceGroupExpanded:
            .element(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true, isExpanded: true))
        case .paymentMethodRow:
            .element(PaymentMethodRowLook.feeAccessibility(Price(amount: 40, currencyCode: "INR")))
        case .swatchPicker:
            .element(SwatchPickerLook.accessibility(InputSampleView.colours[0], isSelected: true, index: 0))
        case .swatchPickerOverflow:
            .element(SwatchPickerLook.overflowAccessibility(1))
        case .swatchPickerTiles:
            .element(SwatchPickerLook.accessibility(
                InputSampleView.colours[0],
                isSelected: true,
                index: 0,
                readsPrice: true
            ))
        case .filterBar:
            .element(FilterBarLook.filtersAccessibility(applied: 2))
        case .filterBarQuick:
            // The filters button, then each quick chip by its facet with its choice as its value: the price's range in
            // full, "From 1,000 Indian rupees to 5,000 Indian rupees", the rating's "4 and up" without its star; then
            // the token of the languages.
            .element(FilterBarLook.quickChipAccessibility(FilterBarLook.quickChips(
                InputSampleView.facetChoices,
                facets: InputSampleView.quickFacets,
                quickFacets: [InputSampleView.price.id]
            )[0]))
        case .optionSearchList:
            .element(SearchableChoiceListLook.accessibility(
                title: Text(verbatim: "Mother tongue"),
                selection: .multiple(.constant(["hindi", "tamil"]), limit: 3)
            ))
        case .optionSearchListSingle:
            .element(ChoiceRowLook.accessibility(isSelected: true, index: 1, isTakingTaps: true))
        case .optionSearchListGrouped:
            // Each letter's heading, and the index of the letters, at its first.
            .element(SectionIndexLook.accessibility(title: Text(verbatim: "B")))
        case .variantPicker, .variantPickerMissing:
            .element(SwatchPickerLook.accessibility(InputSampleView.colours[0], isSelected: true, index: 0))
        case .bundlePicker:
            // A group named by the title, its photos hidden; a toggle a row, the item's always on; Add by its words.
            .element(BundlePickerLook.accessibility(title: Text(verbatim: "Frequently bought together")))
        case .facetSection:
            .element(SectionHeaderLook.titleAccessibility)
        case .facetSectionRange:
            .element(RangeSliderLook.thumbAccessibility(
                .lower,
                title: Text(verbatim: "Price"),
                value: 1_000,
                format: NumberFormat.Style(.currency(code: "INR")).spoken
            ))
        case .facetSectionRating:
            .element(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true))
        case .facetSectionCounts:
            // Each chip reads its count after its title, and Voice Control answers to the title alone.
            .element(ChipGroupLook.chipAccessibility(isUnavailable: false, countedTitle: Text(verbatim: "Cotton")))
        case .facetSectionToggle:
            .system("A toggle facet is the system's switch, named by the facet's title, with no heading above it")
        case .facetSectionSearchable:
            .element(FacetSectionLook.listAccessibility(title: Text(verbatim: "Mother tongue"), summary: .several(2)))
        case .filterSheet:
            // Each facet under its heading, then the bar's group: Clear all and Show 128 results.
            .element(ActionBarLook.accessibility)
        case .preferenceForm:
            // Each facet under its heading, then its Must match switch, named with the facet's title, with the hint of
            // what it does.
            .element(PreferenceFormLook.mustMatchAccessibility(facet: Text(verbatim: "Rating")))
        case .slotPicker:
            // The days a group named by the title, then the shown day's windows a group named by the day: toggles.
            .element(ChipGroupLook.accessibility(title: Text(verbatim: "Delivery slot")))
        case .installmentPlanPicker:
            // A choice group named by the title; each plan one button, read whole, selected while it's chosen.
            .element(ChoiceGroupLook.accessibility(title: Text(verbatim: "Pay in installments")))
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
        case .variantPickerPrices:
            // The chosen storage's chip, then its own price and discount under its name, read as one.
            .element(
                OptionPriceLook.accessibility(
                    OptionPrice(
                        price: Price(amount: 79_900, currencyCode: "INR"),
                        originalPrice: Price(amount: 88_900, currencyCode: "INR")
                    )
                )
            )
        case .filterSheetPanes:
            // The rail first, each facet by its name and how many are chosen in it, the first open.
            .element(FilterSheetLook.railEntryAccessibility(title: Text(verbatim: "Brand"), chosenCount: 2))
        case .locationPicker:
            // Each section under its heading; the app's locate button.
            .element(LocationPickerLook.locateAccessibility)
        case .locationPickerTurnedOff:
            // The location turned off: the permission screen's words, then Open Settings.
            .element(LocationPickerLook.settingsAccessibility)
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    // One case a sample, so it grows with the gallery.
    // swiftlint:disable cyclomatic_complexity function_body_length
    /// What VoiceOver gets from one of the display samples.
    static func displayReading(of sample: DisplaySample) -> Reading {
        switch sample {
        case .priceLabel, .priceLabelDiscounted:
            .element(PriceLabel.accessibility(isAvailable: true))
        case .priceLabelUnavailable:
            .element(PriceLabel.accessibility(isAvailable: false))
        case .priceLabelRange:
            .element(PriceFormat.pricingAccessibility(DisplaySampleView.range))
        case .priceLabelPerPeriod:
            // The amount and its period in words, "15,000 Indian rupees a month".
            .element(PriceFormat.pricingAccessibility(DisplaySampleView.rent))
        case .priceLabelRangePerPeriod:
            .element(PriceFormat.pricingAccessibility(DisplaySampleView.rents))
        case .priceLabelDeal:
            .element(PriceLabel.accessibility(isAvailable: true))
        case .ratingIndicator, .ratingIndicatorCompact:
            .element(RatingIndicatorLook.accessibility(DisplaySampleView.rating))
        case .ratingIndicatorEmpty:
            .element(RatingIndicatorLook.accessibility(RatingSummary(average: 0, count: 0)))
        case .ratingIndicatorPill:
            .element(RatingIndicatorLook.pillAccessibility(DisplaySampleView.rating))
        case .loadedImage:
            .element(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
        case .loadedImageConcealed:
            .element(ImagePlaceholder.Reason.concealed.accessibility(label: nil))
        case .emptyStateFailure:
            .system("ContentUnavailableView reads the title, description and the Try Again button, by its title")
        case .emptyStateIllustration:
            // ContentUnavailableView reads the title and description; the illustration is decoration.
            .hidden(.hidden)
        case .actionBar, .actionBarPrimaryDisabled:
            .element(ActionBarLook.summaryAccessibility)
        case .actionBarLoading:
            .control(
                name: ButtonLoadingLook.accessibility(isLoading: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .actionBarDisabledReason:
            disabledReason("Return window closed on 2 Dec")
        case .actionBarLeading:
            // Store and Chat read first, as a group of their own; each an icon button, or the menu holding them.
            .element(ActionBarLook.leadingAccessibility)
        case .actionBarSystemPrimary:
            // The system's button reads as it reads itself; the summary first.
            .element(ActionBarLook.summaryAccessibility)
        case .categoryTileMarked:
            // Each tile one button read by its title, then its badge's words or Unavailable.
            .element(CategoryTileLook.accessibility(isSelected: false, badge: Text(verbatim: "NEW")))
        case .quotaMeter:
            .element(QuotaMeterLook.accessibility(
                .limited(remaining: 3, total: 5),
                noun: Text(verbatim: "Highlights")
            ))
        case .quotaMeterRenewsInDays:
            // The meter, then its line in its last week, as it shows: "Renews in 5 days".
            .element(QuotaMeterLook.renewalAccessibility(
                .renewsInDays(5),
                calendar: .current,
                timeZone: .current,
                locale: Locale(identifier: "en")
            ))
        case .quotaMeterExhausted:
            .element(QuotaMeterLook.accessibility(
                .limited(remaining: 0, total: 30),
                noun: Text(verbatim: "Contacts you can view")
            ))
        case .quotaMeterUnlimited:
            .element(QuotaMeterLook.accessibility(.unlimited, noun: Text(verbatim: "Likes")))
        case .quotaMeterRenewsOn:
            // The meter, then its line a month out, the day read in full: "Renews on" and the day. The day is a month
            // from when it's drawn, so only its structure is compared here.
            .element(QuotaMeterLook.renewalAccessibility(
                .renewsOn(moment.addingTimeInterval(30 * 24 * 60 * 60)),
                calendar: calendar,
                timeZone: utc,
                locale: Locale(identifier: "en_IN")
            ))
        case .quotaMeterValidTill:
            // The meter, then the last day it's valid, read in full: "Valid till Wednesday, 30 December 2026".
            .element(QuotaMeterLook.renewalAccessibility(
                .validTill(DisplaySampleView.boostsEnd),
                calendar: calendar,
                timeZone: utc,
                locale: Locale(identifier: "en_IN")
            ))
        case .receiptRow:
            receipt(.status(.read))
        case .receiptRowMember:
            receipt(.member(name: "Anya Lal", image: nil, colorSeed: nil))
        case .priceBreakdown:
            .element(PriceBreakdownLook.detailsAccessibility(isExpanded: true))
        case .ratingBreakdown:
            .element(RatingIndicatorLook.accessibility(DisplaySampleView.ratings))
        case .ratingBreakdownEmpty:
            .element(RatingIndicatorLook.accessibility(RatingSummary(average: 0, count: 0)))
        case .productCard, .productCardList:
            productCard(offers: [.save, .add, .explain], isSaved: false)
        case .productCardCompact, .productCardPriceRange, .productCardPricePerPeriod, .productCardPriceRangePerPeriod:
            productCard(offers: [], isSaved: nil)
        case .productCardSoldOut:
            productCard(offers: [.unsave], isSaved: true)
        case .productCardLoading:
            .element(SkeletonAccessibility(isLoading: true).loading ?? .hidden)
        case .productCardAccessory:
            // The app's compare toggle reads after the card, as its own element.
            productCard(offers: [.save, .add, .explain], isSaved: false, menuItems: DisplaySampleView.productMenuItems)
        case .productCardInCart:
            // The stepper reads as part of the card: "In cart, 2" and its steps among the card's actions.
            productCard(offers: [.save, .increaseQuantity, .decreaseQuantity, .explain], isSaved: false, quantity: 2)
        case .promotionTile, .promotionTileApplied, .promotionTileUnavailable:
            // The system reads a card button by its content, the words in the order drawn, "dimmed" while disabled.
            .control(name: nil, target: ButtonChromeLook.labelAccessibility)
        case .cartRow, .cartRowOutOfStock, .cartRowSaved:
            // A group: the words as one element, then the stepper, then each button as its own.
            .element(CartRowLook.wordsAccessibility)
        case .cartRowChoosing:
            // Each line is a choice group's row: one button, its words then any reason, selected while it's chosen.
            .element(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true))
        case .cartRowSelectable:
            // A group, as in the cart, with its checkbox named by the line's title, selected while it's chosen.
            .control(
                name: CartRowLook.markAccessibility(title: DisplaySampleView.cartLine.title, isSelected: true),
                target: ButtonChromeLook.labelAccessibility
            )
        case .cartRowDetailed:
            // A group, as in the cart: highlights, provider, delivery, price and offers read in its words, one element.
            .element(CartRowLook.wordsAccessibility)
        case .cartRowSummary:
            // A line of an order: one element of words, its quantity, and what stops it being ordered last.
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
        case .reviewRow, .reviewRowReported:
            // The rating, title, author, date and badge are one heading; the words, photos and buttons follow.
            .element(ReviewRowLook.headerAccessibility)
        case .reviewRowVariant:
            // The variant is read in the header's one heading, after the date and the badge.
            .element(ReviewRowLook.headerAccessibility)
        case .promotionList:
            // The title a heading with Show all; each offer one element, then its code's copy button, then View terms.
            .element(PromotionListLook.offerAccessibility)
        case .questionAnswerRow:
            // The question and its day one heading; then the answer, the badge, the count, Helpful and the buttons.
            .element(QuestionAnswerRowLook.questionAccessibility)
        case .categoryTile:
            // Each tile one button read by its title; the first selected, as the category shown.
            .element(CategoryTileLook.accessibility(isSelected: true))
        case .collectionCard:
            // Each card one button read by its words, its covers left out; Share a button of its own.
            .element(
                CollectionCardLook.cardAccessibility(title: Text(verbatim: "Birthday ideas"), count: 12, isShared: true)
            )
        // A group: one button, where it stands and when first, then its lines and the count; each action a button.
        case .orderRow: .element(OrderRowLook.headerAccessibility)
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
        case .railSplit:
            // The rail first, each entry a button with its place, the chosen one selected; then the pane's parts.
            .element(RailSplitLook.entryAccessibility(index: 0, count: 4, isChosen: true))
        case .listingRow:
            // One button, read by the offer's words in order, that opens the provider, which Voice Control knows by the
            // provider's words; then the add button, read and known by the app's words.
            listingAdd
        case .listingRowOutOfStock:
            // One button that opens the provider, and no add button.
            .element(listingOffer(provider: "Sold by Hill Road Traders"))
        }
    }
    // swiftlint:enable cyclomatic_complexity function_body_length

    /// A poll option's row for `option`, with `share` of the votes once the results show: one button.
    private static func poll(_ option: PollOption, share: Double?) -> Reading {
        .control(
            name: PollOptionRowLook.accessibility(option: option, share: share, isClosed: false),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// A receipt row for `subject` at the gallery's moment, read in UTC.
    private static func receipt(_ subject: ReceiptRow.Subject) -> Reading {
        .element(ReceiptRowLook.accessibility(subject: subject, date: moment, calendar: calendar, timeZone: utc))
    }
}
