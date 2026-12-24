import SwiftUI

extension View {
    /// Draws text in the font and colour the theme gives `role`, unless the text sets its own.
    ///
    /// The font and colour are given as the environment gives them, so a `Text` that already has a font or a colour
    /// keeps it, and every `Text` below takes the role. The modifier only draws, and writes nothing to the log.
    ///
    /// ```swift
    /// Text("Delivered by Friday").textRole(.secondary)
    /// ```
    ///
    /// It changes nothing VoiceOver reads. Don't use it for words over a picture: lay them on `legibilityScrim(edge:)`
    /// or a surface over media, which colour what's on them.
    ///
    /// - Made of: the theme's font for the role's text style and weight, and the palette's text colour for it.
    /// - Used by: ``ActionTile``, ``AddressCard``,
    ///   ``ActionBar``, ``SwiftUI/View/disabledReason(_:)``,
    ///   ``SearchField``'s accessories' reasons,
    ///   ``CollectionCard``,
    ///   ``AddressForm``'s labels,
    ///   ``ReviewComposer``'s labels,
    ///   ``ProviderCard``,
    ///   ``DealCard``,
    ///   ``BidPanel``,
    ///   ``OrderRow``,
    ///   ``BidHistoryList``,
    ///   ``StoryViewer``'s name and time,
    ///   ``AnswerCard``, ``Bubble``, ``CallHeader``, ``CallRow``, ``CartRow``, ``ChipGroup``,
    ///   ``CategoryTile``,
    ///   ``BundlePicker``, ``GeneratedAnswerCard``, ``VoiceSearchOverlay``,
    ///   ``ChoiceGroup``, ``CodeGroupsText``, ``CompletenessCard``, ``Composer``, ``CouponField``, ``DataTable``,
    ///   ``DeliveryCheck``, ``DetailTemplate``, ``ExpandableText``, ``FacetSection``, ``FactRow``, ``FeatureRow``,
    ///   ``FactList``,
    ///   ``LabelledInput``,
    ///   ``FileCard``, ``Footnote``, ``FormField``, ``FormTemplate``, ``GatedContent``, ``InfoTemplate``, ``LinkCard``,
    ///   ``ListRow``, ``LiveProgressTemplate``, ``LocationCard``,
    ///   ``InstallmentPlanPicker``,
    ///   ``MatchBreakdown``, ``MatchHighlightText``,
    ///   ``MediaControls``, ``MediaThumbnail``, ``MediaViewer``, ``NotificationRow``, ``NumberPad``,
    ///   ``OfferCard``,
    ///   ``OptionSearchList``, ``OriginalPriceText``, ``OutcomeTemplate``, ``ParticipantGrid``, ``PaymentMethodRow``,
    ///   ``PeoplePicker``, ``PermissionPrompt``, ``PersonTitle``, ``PlaceRow``, ``PollCard``, ``PollOptionRow``,
    ///   ``PhotoSlotGrid``,
    ///   ``PreferenceForm``, ``PriceBreakdown``, ``PriceLabel``, ``PriceText``, ``ProductCard``, ``ProfileCard``,
    ///   ``ProfileTile``,
    ///   ``PromotionList``,
    ///   ``QuestionAnswerRow``,
    ///   ``QuantityStepper``, ``QuotaMeter``, ``QuoteBlock``, ``RangeSlider``, ``RatingIndicator``,
    ///   ``ReceiptRow``, ``RecordingBar``, ``ReportForm``, ``RequestActionBar``, ``RequestRow``, ``ReviewRow``,
    ///   ``RingGaugeStyle``, ``RingProgressViewStyle``, ``ScaleIndicator``, ``SearchTemplate``, ``SectionHeader``,
    ///   ``Shelf``,
    ///   ``SettingsTemplate``, ``SharedContactCard``, ``ShipmentTimeline``, ``SignInTemplate``, ``SortMenu``,
    ///   ``StatusTimeline``, ``StepFlowTemplate``, ``StepProgress``, ``StockStatusText``, ``SwatchPicker``,
    ///   ``ThemePicker``, ``ThreadRow``,
    ///   ``StoredBalanceRow``,
    ///   ``RailSplit``,
    ///   ``SheetTemplate``'s title,
    ///   ``ListingRow``'s provider,
    ///   ``Toast``, ``VoiceClipPlayer``, and an app's own text.
    public func textRole(_ role: TextRole) -> some View {
        textLook(role.look)
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            ForEach(TextRole.allCases, id: \.self) { role in
                Text(verbatim: "\(role)").textRole(role)
            }
        }
    }
}
