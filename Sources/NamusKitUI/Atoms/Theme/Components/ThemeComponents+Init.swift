// swiftlint:disable file_length - a parameter, its documentation and its assignment a component: it grows with the kit
extension Theme.Components {
    /// Creates the overrides of each component; none by default, which keeps the theme's own look.
    ///
    /// - Parameters:
    ///   - chip: How chips look.
    ///   - iconButton: How icon buttons look.
    ///   - bubble: How message bubbles are shaped.
    ///   - ratingPicker: How rating pickers look.
    ///   - pageIndicator: How page indicators look.
    ///   - tagList: How tag lists mark highlighted tags.
    ///   - countdown: How countdowns look.
    ///   - stepProgress: How step bars look.
    ///   - statusTimeline: How status timelines look.
    ///   - sectionHeader: How section headers look.
    ///   - expandableText: How expandable text looks.
    ///   - factRow: How fact rows look.
    ///   - priceLabel: How price labels look.
    ///   - ratingIndicator: How rating indicators look.
    ///   - quantityStepper: How quantity steppers look.
    ///   - rangeSlider: How range sliders look.
    ///   - chipGroup: How chip groups lay out their chips.
    ///   - filterToken: How filter tokens look.
    ///   - sortMenu: How sort menus look.
    ///   - loadedImage: How loaded images look.
    ///   - emptyState: How empty states look.
    ///   - actionBar: How action bars look.
    ///   - phoneField: How phone number fields look.
    ///   - formField: How form fields look.
    ///   - cooldownButton: How cooldown buttons look.
    ///   - footnote: How footnotes look.
    ///   - featureRow: How feature rows look.
    ///   - gatedContent: How gated content looks.
    ///   - sponsoredMark: How sponsored marks look.
    ///   - timestampLine: How timestamp lines look.
    ///   - inlineNotice: How inline notices look.
    ///   - typingIndicator: How typing indicators look.
    ///   - reactionStrip: How reaction strips look.
    ///   - reactionPicker: How reaction pickers look.
    ///   - voiceClipPlayer: How voice clip players look.
    ///   - transferOverlay: How transfer overlays look.
    ///   - sendButton: How send buttons look.
    ///   - actionTile: How action tiles look.
    ///   - callHeader: How call headers look.
    ///   - callRow: How call rows look.
    ///   - jumpButton: How jump buttons look.
    ///   - histogramRow: How histogram rows look.
    ///   - swipeActionBar: How swipe action bars look.
    ///   - searchField: How search fields look.
    ///   - searchSuggestionRow: How search suggestion rows look.
    ///   - toast: How toasts look.
    ///   - codeField: How code fields look.
    ///   - copyableText: How copyable texts look.
    ///   - addressCard: How address cards look.
    ///   - avatarPresence: How an avatar's presence dot looks.
    ///   - avatarEditable: How an avatar's edit button looks.
    ///   - avatarRing: How the ring around an avatar looks.
    ///   - avatarStack: How avatar stacks look.
    ///   - couponField: How coupon fields look.
    ///   - pollOptionRow: How poll option rows look.
    ///   - receiptRow: How receipt rows look.
    ///   - holdToConfirmButton: How hold-to-confirm buttons look.
    ///   - numberPad: How number pads look.
    ///   - suggestionChips: How suggestion chips look.
    ///   - quotaMeter: How quota meters look.
    ///   - scaleIndicator: How scale indicators look.
    ///   - thresholdNote: How threshold notes look.
    ///   - completenessCard: How completeness cards look.
    ///   - placeRow: How place rows look.
    ///   - sharedContactCard: How shared contacts' cards look.
    ///   - shutterButton: How shutter buttons look.
    ///   - themePicker: How theme pickers look.
    ///   - dataTable: How data tables look.
    ///   - securityCodeCard: How security code cards look.
    ///   - choiceGroup: How choice groups look.
    ///   - paymentMethodRow: How payment methods' rows look.
    ///   - factList: How fact lists look.
    ///   - priceBreakdown: How price breakdowns look.
    ///   - ratingBreakdown: How rating breakdowns look.
    ///   - swatchPicker: How swatch pickers look.
    ///   - filterBar: How filter bars look.
    ///   - carousel: How carousels look.
    ///   - quoteBlock: How quotes look.
    ///   - linkCard: How link previews look.
    ///   - mediaThumbnail: How photo and video thumbnails look.
    ///   - mediaControls: How a video's or a piece of audio's controls are laid out and step.
    ///   - zoomableImage: How far zoomable images magnify.
    ///   - optionSearchList: How lists people search lay out their title, search and rows.
    ///   - notificationRow: How the entries of a list of what happened lay out.
    ///   - peoplePicker: How lists of people to choose from lay out.
    ///   - threadRow: How a conversation's row lays out its picture and its words.
    ///   - shipmentTimeline: How a shipment's tracking lays out its parts and its items' photos.
    ///   - productCard: How a product's card lays out its photo, its words and its colours.
    ///   - cartRow: How a cart's row lays out its photo and its words.
    ///   - variantPicker: How a variant picker spaces its dimensions.
    ///   - deliveryCheck: How a delivery check spaces its field, its button and its estimate.
    ///   - productGallery: How a product's gallery spaces its pages and its strip of small pictures.
    ///   - reviewRow: How a review's row spaces its parts and draws its photos.
    ///   - facetSection: How a facet's section spaces its heading and its control.
    ///   - cardStack: How a deck of cards insets the stamp a drag shows.
    ///   - quoteBar: How the bar above a composer spaces its quote and its close button.
    ///   - ongoingBar: How the bar for something still going on spaces its parts.
    ///   - personTitle: How a person's title sizes its avatar and spaces its parts.
    ///   - participantTile: How a call's tile insets its parts and sizes its avatar.
    ///   - requestActionBar: How a request's action bar spaces its summary.
    ///   - requestRow: How a request's row spaces its parts and sizes its picture.
    ///   - profileTile: How a profile's tile pads its words and shapes its photo.
    ///   - filterSheet: How a filter sheet pads and spaces its facets.
    ///   - callControls: How a call's controls space their tiles and fill the ones that answer and end it.
    ///   - participantGrid: How a call's grid of people spaces its tiles, sizes your own and the row under someone
    ///     shown large, and how small its tiles get before the rest are counted.
    ///   - profileCard: How much of a person's card its photos keep, and how it pads and spaces the details under them.
    ///   - recordingBar: How a voice recording's bar pads and spaces its parts.
    ///   - mediaViewer: A media viewer's bars.
    ///   - preferenceForm: A form of preferences.
    ///   - composer: How a composer pads and spaces its parts, and how many lines its field grows to.
    ///   - fileCard: How a file's card spaces its parts.
    ///   - mediaMosaic: How an album of photos and videos spaces its tiles.
    ///   - pollCard: How a poll's card spaces its parts.
    ///   - locationCard: How a shared location's card spaces its parts.
    ///   - answerCard: How the card of a person's answer tints its heart.
    ///   - mediaGrid: How a grid of photos and videos sizes and spaces its tiles.
    ///   - photoSlotGrid: How a grid of photo slots lays out its slots.
    ///   - promotionList: How a list of offers spaces its parts.
    ///   - slotPicker: How a slot picker lays out: the space between its days and the shown day's windows.
    ///   - questionAnswerRow: How a question's row lays out: the space between its question, answer and buttons.
    ///   - installmentPlanPicker: How an installment plan picker lays out a plan: the space between its row's lines.
    ///   - categoryTile: How a category tile is drawn: its padding, the space under its picture, the picture's shape.
    ///   - thumbnailStrip: How a strip of photos and videos under a heading sizes and spaces its pictures.
    ///   - collectionCard: How a collection's card spaces its words and its covers.
    ///   - badge: How badges move as their count changes.
    ///   - completionList: How far a list of completions by a field reaches past it before its rows scroll.
    ///   - shelf: How a shelf fits its cards into its width.
    ///   - railSplit: How a rail of choices shares its split with the pane beside it.
    ///   - scanOverlay: How large a scan overlay's aim frame is.
    ///   - celebrationOverlay: How a celebration overlay's sparkle grows.
    ///   - watermark: How watermarks look.
    ///   - stepMarker: How wide step markers are.
    ///   - filledTrack: How thick the filled track is.
    ///   - bundlePicker: How a bundle picker sizes its strip of photos and spaces them.
    ///   - offerCard: How an offer's card spaces its parts.
    public init( // swiftlint:disable:this function_body_length - one parameter a component, so it grows with the kit
        chip: ChipTokens = ChipTokens(),
        iconButton: IconButtonTokens = IconButtonTokens(),
        bubble: BubbleTokens = BubbleTokens(),
        ratingPicker: RatingPickerTokens = RatingPickerTokens(),
        pageIndicator: PageIndicatorTokens = PageIndicatorTokens(),
        tagList: TagListTokens = TagListTokens(),
        countdown: CountdownTokens = CountdownTokens(),
        stepProgress: StepProgressTokens = StepProgressTokens(),
        statusTimeline: StatusTimelineTokens = StatusTimelineTokens(),
        sectionHeader: SectionHeaderTokens = SectionHeaderTokens(),
        expandableText: ExpandableTextTokens = ExpandableTextTokens(),
        factRow: FactRowTokens = FactRowTokens(),
        priceLabel: PriceLabelTokens = PriceLabelTokens(),
        ratingIndicator: RatingIndicatorTokens = RatingIndicatorTokens(),
        quantityStepper: QuantityStepperTokens = QuantityStepperTokens(),
        rangeSlider: RangeSliderTokens = RangeSliderTokens(),
        chipGroup: ChipGroupTokens = ChipGroupTokens(),
        filterToken: FilterTokenTokens = FilterTokenTokens(),
        sortMenu: SortMenuTokens = SortMenuTokens(),
        loadedImage: LoadedImageTokens = LoadedImageTokens(),
        emptyState: EmptyStateTokens = EmptyStateTokens(),
        actionBar: ActionBarTokens = ActionBarTokens(),
        phoneField: PhoneFieldTokens = PhoneFieldTokens(),
        formField: FormFieldTokens = FormFieldTokens(),
        cooldownButton: CooldownButtonTokens = CooldownButtonTokens(),
        footnote: FootnoteTokens = FootnoteTokens(),
        featureRow: FeatureRowTokens = FeatureRowTokens(),
        gatedContent: GatedContentTokens = GatedContentTokens(),
        sponsoredMark: SponsoredMarkTokens = SponsoredMarkTokens(),
        timestampLine: TimestampLineTokens = TimestampLineTokens(),
        inlineNotice: InlineNoticeTokens = InlineNoticeTokens(),
        typingIndicator: TypingIndicatorTokens = TypingIndicatorTokens(),
        reactionStrip: ReactionStripTokens = ReactionStripTokens(),
        reactionPicker: ReactionPickerTokens = ReactionPickerTokens(),
        voiceClipPlayer: VoiceClipPlayerTokens = VoiceClipPlayerTokens(),
        transferOverlay: TransferOverlayTokens = TransferOverlayTokens(),
        sendButton: SendButtonTokens = SendButtonTokens(),
        actionTile: ActionTileTokens = ActionTileTokens(),
        callHeader: CallHeaderTokens = CallHeaderTokens(),
        callRow: CallRowTokens = CallRowTokens(),
        jumpButton: JumpButtonTokens = JumpButtonTokens(),
        histogramRow: HistogramRowTokens = HistogramRowTokens(),
        swipeActionBar: SwipeActionBarTokens = SwipeActionBarTokens(),
        searchField: SearchFieldTokens = SearchFieldTokens(),
        searchSuggestionRow: SearchSuggestionRowTokens = SearchSuggestionRowTokens(),
        toast: ToastTokens = ToastTokens(),
        codeField: CodeFieldTokens = CodeFieldTokens(),
        copyableText: CopyableTextTokens = CopyableTextTokens(),
        addressCard: AddressCardTokens = AddressCardTokens(),
        avatarPresence: AvatarPresenceTokens = AvatarPresenceTokens(),
        avatarEditable: AvatarEditableTokens = AvatarEditableTokens(),
        avatarRing: AvatarRingTokens = AvatarRingTokens(),
        avatarStack: AvatarStackTokens = AvatarStackTokens(),
        couponField: CouponFieldTokens = CouponFieldTokens(),
        pollOptionRow: PollOptionRowTokens = PollOptionRowTokens(),
        receiptRow: ReceiptRowTokens = ReceiptRowTokens(),
        holdToConfirmButton: HoldToConfirmButtonTokens = HoldToConfirmButtonTokens(),
        numberPad: NumberPadTokens = NumberPadTokens(),
        suggestionChips: SuggestionChipsTokens = SuggestionChipsTokens(),
        quotaMeter: QuotaMeterTokens = QuotaMeterTokens(),
        scaleIndicator: ScaleIndicatorTokens = ScaleIndicatorTokens(),
        thresholdNote: ThresholdNoteTokens = ThresholdNoteTokens(),
        completenessCard: CompletenessCardTokens = CompletenessCardTokens(),
        placeRow: PlaceRowTokens = PlaceRowTokens(),
        sharedContactCard: SharedContactCardTokens = SharedContactCardTokens(),
        shutterButton: ShutterButtonTokens = ShutterButtonTokens(),
        themePicker: ThemePickerTokens = ThemePickerTokens(),
        dataTable: DataTableTokens = DataTableTokens(),
        securityCodeCard: SecurityCodeCardTokens = SecurityCodeCardTokens(),
        choiceGroup: ChoiceGroupTokens = ChoiceGroupTokens(),
        paymentMethodRow: PaymentMethodRowTokens = PaymentMethodRowTokens(),
        factList: FactListTokens = FactListTokens(),
        priceBreakdown: PriceBreakdownTokens = PriceBreakdownTokens(),
        ratingBreakdown: RatingBreakdownTokens = RatingBreakdownTokens(),
        swatchPicker: SwatchPickerTokens = SwatchPickerTokens(),
        filterBar: FilterBarTokens = FilterBarTokens(),
        carousel: CarouselTokens = CarouselTokens(),
        quoteBlock: QuoteBlockTokens = QuoteBlockTokens(),
        linkCard: LinkCardTokens = LinkCardTokens(),
        mediaThumbnail: MediaThumbnailTokens = MediaThumbnailTokens(),
        mediaControls: MediaControlsTokens = MediaControlsTokens(),
        zoomableImage: ZoomableImageTokens = ZoomableImageTokens(),
        optionSearchList: OptionSearchListTokens = OptionSearchListTokens(),
        notificationRow: NotificationRowTokens = NotificationRowTokens(),
        peoplePicker: PeoplePickerTokens = PeoplePickerTokens(),
        threadRow: ThreadRowTokens = ThreadRowTokens(),
        shipmentTimeline: ShipmentTimelineTokens = ShipmentTimelineTokens(),
        productCard: ProductCardTokens = ProductCardTokens(),
        cartRow: CartRowTokens = CartRowTokens(),
        variantPicker: VariantPickerTokens = VariantPickerTokens(),
        deliveryCheck: DeliveryCheckTokens = DeliveryCheckTokens(),
        productGallery: ProductGalleryTokens = ProductGalleryTokens(),
        reviewRow: ReviewRowTokens = ReviewRowTokens(),
        facetSection: FacetSectionTokens = FacetSectionTokens(),
        cardStack: CardStackTokens = CardStackTokens(),
        quoteBar: QuoteBarTokens = QuoteBarTokens(),
        ongoingBar: OngoingBarTokens = OngoingBarTokens(),
        personTitle: PersonTitleTokens = PersonTitleTokens(),
        participantTile: ParticipantTileTokens = ParticipantTileTokens(),
        requestActionBar: RequestActionBarTokens = RequestActionBarTokens(),
        requestRow: RequestRowTokens = RequestRowTokens(),
        profileTile: ProfileTileTokens = ProfileTileTokens(),
        filterSheet: FilterSheetTokens = FilterSheetTokens(),
        callControls: CallControlsTokens = CallControlsTokens(),
        participantGrid: ParticipantGridTokens = ParticipantGridTokens(),
        profileCard: ProfileCardTokens = ProfileCardTokens(),
        recordingBar: RecordingBarTokens = RecordingBarTokens(),
        mediaViewer: MediaViewerTokens = MediaViewerTokens(),
        preferenceForm: PreferenceFormTokens = PreferenceFormTokens(),
        composer: ComposerTokens = ComposerTokens(),
        fileCard: FileCardTokens = FileCardTokens(),
        mediaMosaic: MediaMosaicTokens = MediaMosaicTokens(),
        pollCard: PollCardTokens = PollCardTokens(),
        locationCard: LocationCardTokens = LocationCardTokens(),
        answerCard: AnswerCardTokens = AnswerCardTokens(),
        mediaGrid: MediaGridTokens = MediaGridTokens(),
        photoSlotGrid: PhotoSlotGridTokens = PhotoSlotGridTokens(),
        promotionList: PromotionListTokens = PromotionListTokens(),
        slotPicker: SlotPickerTokens = SlotPickerTokens(),
        questionAnswerRow: QuestionAnswerRowTokens = QuestionAnswerRowTokens(),
        installmentPlanPicker: InstallmentPlanPickerTokens = InstallmentPlanPickerTokens(),
        categoryTile: CategoryTileTokens = CategoryTileTokens(),
        thumbnailStrip: ThumbnailStripTokens = ThumbnailStripTokens(),
        collectionCard: CollectionCardTokens = CollectionCardTokens(),
        badge: BadgeTokens = BadgeTokens(),
        completionList: CompletionListTokens = CompletionListTokens(),
        shelf: ShelfTokens = ShelfTokens(),
        railSplit: RailSplitTokens = RailSplitTokens(),
        scanOverlay: ScanOverlayTokens = ScanOverlayTokens(),
        celebrationOverlay: CelebrationOverlayTokens = CelebrationOverlayTokens(),
        watermark: WatermarkTokens = WatermarkTokens(),
        stepMarker: StepMarkerTokens = StepMarkerTokens(),
        filledTrack: FilledTrackTokens = FilledTrackTokens(),
        bundlePicker: BundlePickerTokens = BundlePickerTokens(),
        offerCard: OfferCardTokens = OfferCardTokens()
    ) {
        self.chip = chip
        self.iconButton = iconButton
        self.bubble = bubble
        self.ratingPicker = ratingPicker
        self.pageIndicator = pageIndicator
        self.tagList = tagList
        self.countdown = countdown
        self.stepProgress = stepProgress
        self.statusTimeline = statusTimeline
        self.sectionHeader = sectionHeader
        self.expandableText = expandableText
        self.factRow = factRow
        self.priceLabel = priceLabel
        self.ratingIndicator = ratingIndicator
        self.quantityStepper = quantityStepper
        self.rangeSlider = rangeSlider
        self.chipGroup = chipGroup
        self.filterToken = filterToken
        self.sortMenu = sortMenu
        self.loadedImage = loadedImage
        self.emptyState = emptyState
        self.actionBar = actionBar
        self.phoneField = phoneField
        self.formField = formField
        self.cooldownButton = cooldownButton
        self.footnote = footnote
        self.featureRow = featureRow
        self.gatedContent = gatedContent
        self.sponsoredMark = sponsoredMark
        self.timestampLine = timestampLine
        self.inlineNotice = inlineNotice
        self.typingIndicator = typingIndicator
        self.reactionStrip = reactionStrip
        self.reactionPicker = reactionPicker
        self.voiceClipPlayer = voiceClipPlayer
        self.transferOverlay = transferOverlay
        self.sendButton = sendButton
        self.actionTile = actionTile
        self.callHeader = callHeader
        self.callRow = callRow
        self.jumpButton = jumpButton
        self.histogramRow = histogramRow
        self.swipeActionBar = swipeActionBar
        self.searchField = searchField
        self.searchSuggestionRow = searchSuggestionRow
        self.toast = toast
        self.codeField = codeField
        self.copyableText = copyableText
        self.addressCard = addressCard
        self.avatarPresence = avatarPresence
        self.avatarEditable = avatarEditable
        self.avatarRing = avatarRing
        self.avatarStack = avatarStack
        self.couponField = couponField
        self.pollOptionRow = pollOptionRow
        self.receiptRow = receiptRow
        self.holdToConfirmButton = holdToConfirmButton
        self.numberPad = numberPad
        self.suggestionChips = suggestionChips
        self.quotaMeter = quotaMeter
        self.scaleIndicator = scaleIndicator
        self.thresholdNote = thresholdNote
        self.completenessCard = completenessCard
        self.placeRow = placeRow
        self.sharedContactCard = sharedContactCard
        self.shutterButton = shutterButton
        self.themePicker = themePicker
        self.dataTable = dataTable
        self.securityCodeCard = securityCodeCard
        self.choiceGroup = choiceGroup
        self.paymentMethodRow = paymentMethodRow
        self.factList = factList
        self.priceBreakdown = priceBreakdown
        self.ratingBreakdown = ratingBreakdown
        self.swatchPicker = swatchPicker
        self.filterBar = filterBar
        self.carousel = carousel
        self.quoteBlock = quoteBlock
        self.linkCard = linkCard
        self.mediaThumbnail = mediaThumbnail
        self.mediaControls = mediaControls
        self.zoomableImage = zoomableImage
        self.optionSearchList = optionSearchList
        self.notificationRow = notificationRow
        self.peoplePicker = peoplePicker
        self.threadRow = threadRow
        self.shipmentTimeline = shipmentTimeline
        self.productCard = productCard
        self.cartRow = cartRow
        self.variantPicker = variantPicker
        self.deliveryCheck = deliveryCheck
        self.productGallery = productGallery
        self.reviewRow = reviewRow
        self.facetSection = facetSection
        self.cardStack = cardStack
        self.quoteBar = quoteBar
        self.ongoingBar = ongoingBar
        self.personTitle = personTitle
        self.participantTile = participantTile
        self.requestActionBar = requestActionBar
        self.requestRow = requestRow
        self.profileTile = profileTile
        self.filterSheet = filterSheet
        self.callControls = callControls
        self.participantGrid = participantGrid
        self.profileCard = profileCard
        self.recordingBar = recordingBar
        self.mediaViewer = mediaViewer
        self.preferenceForm = preferenceForm
        self.composer = composer
        self.fileCard = fileCard
        self.mediaMosaic = mediaMosaic
        self.pollCard = pollCard
        self.locationCard = locationCard
        self.answerCard = answerCard
        self.mediaGrid = mediaGrid
        self.photoSlotGrid = photoSlotGrid
        self.promotionList = promotionList
        self.slotPicker = slotPicker
        self.questionAnswerRow = questionAnswerRow
        self.installmentPlanPicker = installmentPlanPicker
        self.categoryTile = categoryTile
        self.thumbnailStrip = thumbnailStrip
        self.collectionCard = collectionCard
        self.badge = badge
        self.completionList = completionList
        self.shelf = shelf
        self.railSplit = railSplit
        self.scanOverlay = scanOverlay
        self.celebrationOverlay = celebrationOverlay
        self.watermark = watermark
        self.stepMarker = stepMarker
        self.filledTrack = filledTrack
        self.bundlePicker = bundlePicker
        self.offerCard = offerCard
    }
}
