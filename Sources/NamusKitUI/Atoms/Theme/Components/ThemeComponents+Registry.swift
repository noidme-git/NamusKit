extension Theme.Components {
    /// One component's tokens, as the registry holds them: the name the log writes, how a nearer layer's tokens go over
    /// these, and whether two sets of components differ there.
    struct Registered: Sendable {
        /// The component's name, as the log writes it: its property's.
        let name: String
        /// The property that holds the component's tokens, the one `name` names.
        let tokens: PartialKeyPath<Theme.Components> & Sendable
        /// Sets the component's tokens in the first components to theirs with each value the second's sets in place.
        let overlay: @Sendable (inout Theme.Components, Theme.Components) -> Void
        /// Whether the component's tokens differ between two sets of components.
        let differs: @Sendable (Theme.Components, Theme.Components) -> Bool

        /// The component `name`, whose tokens are at `tokens`, and which `merge` lays a nearer layer's over.
        init<Tokens: Hashable & Sendable>(
            _ name: String,
            _ tokens: WritableKeyPath<Theme.Components, Tokens> & Sendable,
            overriddenBy merge: @escaping @Sendable (Tokens, Tokens) -> Tokens
        ) {
            self.name = name
            self.tokens = tokens
            overlay = { components, overrides in
                components[keyPath: tokens] = merge(components[keyPath: tokens], overrides[keyPath: tokens])
            }
            differs = { $0[keyPath: tokens] != $1[keyPath: tokens] }
        }
    }

    /// Every component, in the order its tokens are declared: the one list that merges the layers and names what an
    /// override changes, so a component added here is never merged without being logged, or the other way round.
    static let registry: [Registered] = [
        Registered("chip", \.chip) { $0.overridden(by: $1) },
        Registered("iconButton", \.iconButton) { $0.overridden(by: $1) },
        Registered("bubble", \.bubble) { $0.overridden(by: $1) },
        Registered("ratingPicker", \.ratingPicker) { $0.overridden(by: $1) },
        Registered("pageIndicator", \.pageIndicator) { $0.overridden(by: $1) },
        Registered("tagList", \.tagList) { $0.overridden(by: $1) },
        Registered("countdown", \.countdown) { $0.overridden(by: $1) },
        Registered("stepProgress", \.stepProgress) { $0.overridden(by: $1) },
        Registered("statusTimeline", \.statusTimeline) { $0.overridden(by: $1) },
        Registered("sectionHeader", \.sectionHeader) { $0.overridden(by: $1) },
        Registered("expandableText", \.expandableText) { $0.overridden(by: $1) },
        Registered("factRow", \.factRow) { $0.overridden(by: $1) },
        Registered("priceLabel", \.priceLabel) { $0.overridden(by: $1) },
        Registered("ratingIndicator", \.ratingIndicator) { $0.overridden(by: $1) },
        Registered("quantityStepper", \.quantityStepper) { $0.overridden(by: $1) },
        Registered("rangeSlider", \.rangeSlider) { $0.overridden(by: $1) },
        Registered("chipGroup", \.chipGroup) { $0.overridden(by: $1) },
        Registered("filterToken", \.filterToken) { $0.overridden(by: $1) },
        Registered("sortMenu", \.sortMenu) { $0.overridden(by: $1) },
        Registered("loadedImage", \.loadedImage) { $0.overridden(by: $1) },
        Registered("emptyState", \.emptyState) { $0.overridden(by: $1) },
        Registered("actionBar", \.actionBar) { $0.overridden(by: $1) },
        Registered("phoneField", \.phoneField) { $0.overridden(by: $1) },
        Registered("formField", \.formField) { $0.overridden(by: $1) },
        Registered("cooldownButton", \.cooldownButton) { $0.overridden(by: $1) },
        Registered("footnote", \.footnote) { $0.overridden(by: $1) },
        Registered("featureRow", \.featureRow) { $0.overridden(by: $1) },
        Registered("gatedContent", \.gatedContent) { $0.overridden(by: $1) },
        Registered("sponsoredMark", \.sponsoredMark) { $0.overridden(by: $1) },
        Registered("timestampLine", \.timestampLine) { $0.overridden(by: $1) },
        Registered("inlineNotice", \.inlineNotice) { $0.overridden(by: $1) },
        Registered("typingIndicator", \.typingIndicator) { $0.overridden(by: $1) },
        Registered("reactionStrip", \.reactionStrip) { $0.overridden(by: $1) },
        Registered("reactionPicker", \.reactionPicker) { $0.overridden(by: $1) },
        Registered("voiceClipPlayer", \.voiceClipPlayer) { $0.overridden(by: $1) },
        Registered("transferOverlay", \.transferOverlay) { $0.overridden(by: $1) },
        Registered("sendButton", \.sendButton) { $0.overridden(by: $1) },
        Registered("actionTile", \.actionTile) { $0.overridden(by: $1) },
        Registered("callHeader", \.callHeader) { $0.overridden(by: $1) },
        Registered("callRow", \.callRow) { $0.overridden(by: $1) },
        Registered("jumpButton", \.jumpButton) { $0.overridden(by: $1) },
        Registered("histogramRow", \.histogramRow) { $0.overridden(by: $1) },
        Registered("swipeActionBar", \.swipeActionBar) { $0.overridden(by: $1) },
        Registered("searchField", \.searchField) { $0.overridden(by: $1) },
        Registered("searchSuggestionRow", \.searchSuggestionRow) { $0.overridden(by: $1) },
        Registered("toast", \.toast) { $0.overridden(by: $1) },
        Registered("codeField", \.codeField) { $0.overridden(by: $1) },
        Registered("copyableText", \.copyableText) { $0.overridden(by: $1) },
        Registered("addressCard", \.addressCard) { $0.overridden(by: $1) },
        Registered("avatarPresence", \.avatarPresence) { $0.overridden(by: $1) },
        Registered("avatarEditable", \.avatarEditable) { $0.overridden(by: $1) },
        Registered("avatarRing", \.avatarRing) { $0.overridden(by: $1) },
        Registered("avatarStack", \.avatarStack) { $0.overridden(by: $1) },
        Registered("couponField", \.couponField) { $0.overridden(by: $1) },
        Registered("pollOptionRow", \.pollOptionRow) { $0.overridden(by: $1) },
        Registered("receiptRow", \.receiptRow) { $0.overridden(by: $1) },
        Registered("holdToConfirmButton", \.holdToConfirmButton) { $0.overridden(by: $1) },
        Registered("numberPad", \.numberPad) { $0.overridden(by: $1) },
        Registered("suggestionChips", \.suggestionChips) { $0.overridden(by: $1) },
        Registered("quotaMeter", \.quotaMeter) { $0.overridden(by: $1) },
        Registered("scaleIndicator", \.scaleIndicator) { $0.overridden(by: $1) },
        Registered("thresholdNote", \.thresholdNote) { $0.overridden(by: $1) },
        Registered("completenessCard", \.completenessCard) { $0.overridden(by: $1) },
        Registered("placeRow", \.placeRow) { $0.overridden(by: $1) },
        Registered("sharedContactCard", \.sharedContactCard) { $0.overridden(by: $1) },
        Registered("shutterButton", \.shutterButton) { $0.overridden(by: $1) },
        Registered("themePicker", \.themePicker) { $0.overridden(by: $1) },
        Registered("dataTable", \.dataTable) { $0.overridden(by: $1) },
        Registered("securityCodeCard", \.securityCodeCard) { $0.overridden(by: $1) },
        Registered("choiceGroup", \.choiceGroup) { $0.overridden(by: $1) },
        Registered("paymentMethodRow", \.paymentMethodRow) { $0.overridden(by: $1) },
        Registered("factList", \.factList) { $0.overridden(by: $1) },
        Registered("priceBreakdown", \.priceBreakdown) { $0.overridden(by: $1) },
        Registered("ratingBreakdown", \.ratingBreakdown) { $0.overridden(by: $1) },
        Registered("swatchPicker", \.swatchPicker) { $0.overridden(by: $1) },
        Registered("filterBar", \.filterBar) { $0.overridden(by: $1) },
        Registered("carousel", \.carousel) { $0.overridden(by: $1) },
        Registered("quoteBlock", \.quoteBlock) { $0.overridden(by: $1) },
        Registered("linkCard", \.linkCard) { $0.overridden(by: $1) },
        Registered("mediaThumbnail", \.mediaThumbnail) { $0.overridden(by: $1) },
        Registered("mediaControls", \.mediaControls) { $0.overridden(by: $1) },
        Registered("zoomableImage", \.zoomableImage) { $0.overridden(by: $1) },
        Registered("optionSearchList", \.optionSearchList) { $0.overridden(by: $1) },
        Registered("notificationRow", \.notificationRow) { $0.overridden(by: $1) },
        Registered("peoplePicker", \.peoplePicker) { $0.overridden(by: $1) },
        Registered("threadRow", \.threadRow) { $0.overridden(by: $1) },
        Registered("shipmentTimeline", \.shipmentTimeline) { $0.overridden(by: $1) },
        Registered("productCard", \.productCard) { $0.overridden(by: $1) },
        Registered("cartRow", \.cartRow) { $0.overridden(by: $1) },
        Registered("variantPicker", \.variantPicker) { $0.overridden(by: $1) },
        Registered("deliveryCheck", \.deliveryCheck) { $0.overridden(by: $1) },
        Registered("productGallery", \.productGallery) { $0.overridden(by: $1) },
        Registered("reviewRow", \.reviewRow) { $0.overridden(by: $1) },
        Registered("facetSection", \.facetSection) { $0.overridden(by: $1) },
        Registered("cardStack", \.cardStack) { $0.overridden(by: $1) },
        Registered("quoteBar", \.quoteBar) { $0.overridden(by: $1) },
        Registered("ongoingBar", \.ongoingBar) { $0.overridden(by: $1) },
        Registered("personTitle", \.personTitle) { $0.overridden(by: $1) },
        Registered("participantTile", \.participantTile) { $0.overridden(by: $1) },
        Registered("requestActionBar", \.requestActionBar) { $0.overridden(by: $1) },
        Registered("requestRow", \.requestRow) { $0.overridden(by: $1) },
        Registered("profileTile", \.profileTile) { $0.overridden(by: $1) },
        Registered("filterSheet", \.filterSheet) { $0.overridden(by: $1) },
        Registered("callControls", \.callControls) { $0.overridden(by: $1) },
        Registered("participantGrid", \.participantGrid) { $0.overridden(by: $1) },
        Registered("profileCard", \.profileCard) { $0.overridden(by: $1) },
        Registered("recordingBar", \.recordingBar) { $0.overridden(by: $1) },
        Registered("mediaViewer", \.mediaViewer) { $0.overridden(by: $1) },
        Registered("preferenceForm", \.preferenceForm) { $0.overridden(by: $1) },
        Registered("composer", \.composer) { $0.overridden(by: $1) },
        Registered("fileCard", \.fileCard) { $0.overridden(by: $1) },
        Registered("mediaMosaic", \.mediaMosaic) { $0.overridden(by: $1) },
        Registered("pollCard", \.pollCard) { $0.overridden(by: $1) },
        Registered("locationCard", \.locationCard) { $0.overridden(by: $1) },
        Registered("answerCard", \.answerCard) { $0.overridden(by: $1) },
        Registered("mediaGrid", \.mediaGrid) { $0.overridden(by: $1) },
        Registered("photoSlotGrid", \.photoSlotGrid) { $0.overridden(by: $1) },
        Registered("promotionList", \.promotionList) { $0.overridden(by: $1) },
        Registered("slotPicker", \.slotPicker) { $0.overridden(by: $1) },
        Registered("questionAnswerRow", \.questionAnswerRow) { $0.overridden(by: $1) },
        Registered("installmentPlanPicker", \.installmentPlanPicker) { $0.overridden(by: $1) },
        Registered("categoryTile", \.categoryTile) { $0.overridden(by: $1) },
        Registered("thumbnailStrip", \.thumbnailStrip) { $0.overridden(by: $1) },
        Registered("collectionCard", \.collectionCard) { $0.overridden(by: $1) },
        Registered("badge", \.badge) { $0.overridden(by: $1) },
        Registered("completionList", \.completionList) { $0.overridden(by: $1) },
        Registered("shelf", \.shelf) { $0.overridden(by: $1) },
        Registered("railSplit", \.railSplit) { $0.overridden(by: $1) },
        Registered("scanOverlay", \.scanOverlay) { $0.overridden(by: $1) },
        Registered("celebrationOverlay", \.celebrationOverlay) { $0.overridden(by: $1) },
        Registered("watermark", \.watermark) { $0.overridden(by: $1) },
        Registered("stepMarker", \.stepMarker) { $0.overridden(by: $1) },
        Registered("filledTrack", \.filledTrack) { $0.overridden(by: $1) },
        Registered("bundlePicker", \.bundlePicker) { $0.overridden(by: $1) },
        Registered("offerCard", \.offerCard) { $0.overridden(by: $1) }
    ]

    /// These components with each value `overrides` sets in place of this one: the layer drawn nearer wins.
    func overridden(by overrides: Theme.Components) -> Theme.Components {
        Self.registry.reduce(into: self) { components, component in
            component.overlay(&components, overrides)
        }
    }

    /// The names of the components these overrides change, as the log writes them: "chip", "iconButton",
    /// "bubble", "priceLabel" and so on.
    var overriddenNames: [String] {
        names(differingFrom: Theme.Components())
    }

    /// The names of the components whose tokens differ between these and `other`, as the log writes them, in the
    /// registry's order.
    func names(differingFrom other: Theme.Components) -> [String] {
        Self.registry.filter { $0.differs(self, other) }.map(\.name)
    }
}
