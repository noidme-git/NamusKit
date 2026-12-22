import NamusKitCore
import SwiftUI

extension Theme {
    /// Values that change one kind of component without a theme of its own: every chip, every icon button, every
    /// bubble, in the whole app or in one part of it.
    ///
    /// Each component has a tokens type whose values are all optional: nil keeps the theme's own, worked out where the
    /// component is drawn. Set them on a theme for the whole app, or on one part of it with
    /// `componentTokens(_:_:)`:
    ///
    /// ```swift
    /// var components = Theme.Components()
    /// components.chip = ChipTokens(shape: .roundedRectangle, selectedTone: .success)
    /// let theme = Theme(brand: brand, components: components)
    ///
    /// FilterBar()
    ///     .componentTokens(\.chip, ChipTokens(padding: Theme.ControlPadding(vertical: 4, horizontal: 10)))
    /// ```
    ///
    /// A component's look comes from three layers, each over the one before, value by value: the theme's standard
    /// tokens, then the theme's components, then the overrides of the part of the app it's drawn in, the nearest
    /// last. The kit's accessibility rules come after all three, in one place, so no override breaks them: taps count
    /// over at least ``HitArea/minimumSize``, people act on nothing without the theme's edge for it (at least thin with
    /// Increase Contrast), Reduce Transparency turns any material solid, and motion goes through the theme's
    /// ``MotionStyle``. Overrides are values, not code: a theme's are compared with it, are values an app can map into
    /// its own design-token format, and give their colours as a ``Tone``, never as a colour, so ``verify(overrides:)``
    /// checks that they read: a theme's own alone, a part of the app's when it passes them as the overrides.
    ///
    /// Tokens are design decisions below every level of component, so these hold a molecule's or an organism's as
    /// well as an atom's, and name the component each styles, without using it. A component's tokens are added at
    /// the end of three lists, in the same order: a property here, a parameter of the initialiser that takes them
    /// all, and an entry in the registry that merges and names them (`ThemeComponents+Registry.swift`).
    public struct Components: Sendable, Hashable {
        /// How chips look: ``Chip`` and ``ChipToggleStyle``.
        public var chip = ChipTokens()
        /// How icon buttons look: ``IconButton``.
        public var iconButton = IconButtonTokens()
        /// How message bubbles are shaped: ``BubbleShape``.
        public var bubble = BubbleTokens()
        /// How rating pickers look: ``RatingPicker``.
        public var ratingPicker = RatingPickerTokens()
        /// How page indicators look: ``PageIndicator``.
        public var pageIndicator = PageIndicatorTokens()
        /// How tag lists mark highlighted tags: ``TagList``.
        public var tagList = TagListTokens()
        /// How countdowns look: ``Countdown``.
        public var countdown = CountdownTokens()
        /// How step bars look: ``StepProgress``.
        public var stepProgress = StepProgressTokens()
        /// How status timelines look: ``StatusTimeline``.
        public var statusTimeline = StatusTimelineTokens()
        /// How section headers look: ``SectionHeader``.
        public var sectionHeader = SectionHeaderTokens()
        /// How expandable text looks: ``ExpandableText``.
        public var expandableText = ExpandableTextTokens()
        /// How fact rows look: ``FactRow``.
        public var factRow = FactRowTokens()
        /// How price labels look: ``PriceLabel``.
        public var priceLabel = PriceLabelTokens()
        /// How rating indicators look: ``RatingIndicator``.
        public var ratingIndicator = RatingIndicatorTokens()
        /// How quantity steppers look: ``QuantityStepper``.
        public var quantityStepper = QuantityStepperTokens()
        /// How range sliders look: ``RangeSlider``.
        public var rangeSlider = RangeSliderTokens()
        /// How chip groups lay out their chips: ``ChipGroup``.
        public var chipGroup = ChipGroupTokens()
        /// How filter tokens look: ``FilterToken``.
        public var filterToken = FilterTokenTokens()
        /// How sort menus look: ``SortMenu``.
        public var sortMenu = SortMenuTokens()
        /// How loaded images look: ``LoadedImage``.
        public var loadedImage = LoadedImageTokens()
        /// How empty states look: ``EmptyState``.
        public var emptyState = EmptyStateTokens()
        /// How action bars look: ``ActionBar``.
        public var actionBar = ActionBarTokens()
        /// How phone number fields look: ``PhoneField``.
        public var phoneField = PhoneFieldTokens()
        /// How form fields look: ``FormField``.
        public var formField = FormFieldTokens()
        /// How cooldown buttons look: ``CooldownButton``.
        public var cooldownButton = CooldownButtonTokens()
        /// How footnotes look: ``Footnote``.
        public var footnote = FootnoteTokens()
        /// How feature rows look: ``FeatureRow``.
        public var featureRow = FeatureRowTokens()
        /// How gated content looks: ``GatedContent``.
        public var gatedContent = GatedContentTokens()
        /// How sponsored marks look: ``SponsoredMark``.
        public var sponsoredMark = SponsoredMarkTokens()
        /// How timestamp lines look: ``TimestampLine``.
        public var timestampLine = TimestampLineTokens()
        /// How inline notices look: ``InlineNotice``.
        public var inlineNotice = InlineNoticeTokens()
        /// How typing indicators look: ``TypingIndicator``.
        public var typingIndicator = TypingIndicatorTokens()
        /// How reaction strips look: ``ReactionStrip``.
        public var reactionStrip = ReactionStripTokens()
        /// How reaction pickers look: ``ReactionPicker``.
        public var reactionPicker = ReactionPickerTokens()
        /// How voice clip players look: ``VoiceClipPlayer``.
        public var voiceClipPlayer = VoiceClipPlayerTokens()
        /// How transfer overlays look: ``TransferOverlay``.
        public var transferOverlay = TransferOverlayTokens()
        /// How send buttons look: ``SendButton``.
        public var sendButton = SendButtonTokens()
        /// How action tiles look: ``ActionTile``.
        public var actionTile = ActionTileTokens()
        /// How call headers look: ``CallHeader``.
        public var callHeader = CallHeaderTokens()
        /// How call rows look: ``CallRow``.
        public var callRow = CallRowTokens()
        /// How jump buttons look: ``JumpButton``.
        public var jumpButton = JumpButtonTokens()
        /// How histogram rows look: ``HistogramRow``.
        public var histogramRow = HistogramRowTokens()
        /// How swipe action bars look: ``SwipeActionBar``.
        public var swipeActionBar = SwipeActionBarTokens()
        /// How search fields look: ``SearchField``.
        public var searchField = SearchFieldTokens()
        /// How search suggestion rows look: ``SearchSuggestionRow``.
        public var searchSuggestionRow = SearchSuggestionRowTokens()
        /// How toasts look: ``Toast``.
        public var toast = ToastTokens()
        /// How code fields look: ``CodeField``.
        public var codeField = CodeFieldTokens()
        /// How copyable texts look: ``CopyableText``.
        public var copyableText = CopyableTextTokens()
        /// How address cards look: ``AddressCard``.
        public var addressCard = AddressCardTokens()
        /// How an avatar's presence dot looks: `presence(_:)` on ``Avatar``.
        public var avatarPresence = AvatarPresenceTokens()
        /// How an avatar's edit button looks: `editable(action:)` on ``Avatar``.
        public var avatarEditable = AvatarEditableTokens()
        /// How the ring around an avatar looks: `ring(_:)` on ``Avatar``.
        public var avatarRing = AvatarRingTokens()
        /// How avatar stacks look: ``AvatarStack``.
        public var avatarStack = AvatarStackTokens()
        /// How coupon fields look: ``CouponField``.
        public var couponField = CouponFieldTokens()
        /// How poll option rows look: ``PollOptionRow``.
        public var pollOptionRow = PollOptionRowTokens()
        /// How receipt rows look: ``ReceiptRow``.
        public var receiptRow = ReceiptRowTokens()
        /// How hold-to-confirm buttons look: ``HoldToConfirmButton``.
        public var holdToConfirmButton = HoldToConfirmButtonTokens()
        /// How number pads look: ``NumberPad``.
        public var numberPad = NumberPadTokens()
        /// How suggestion chips look: ``SuggestionChips``.
        public var suggestionChips = SuggestionChipsTokens()
        /// How quota meters look: ``QuotaMeter``.
        public var quotaMeter = QuotaMeterTokens()
        /// How scale indicators look: ``ScaleIndicator``.
        public var scaleIndicator = ScaleIndicatorTokens()
        /// How threshold notes look: ``ThresholdNote``.
        public var thresholdNote = ThresholdNoteTokens()
        /// How completeness cards look: ``CompletenessCard``.
        public var completenessCard = CompletenessCardTokens()
        /// How place rows look: ``PlaceRow``.
        public var placeRow = PlaceRowTokens()
        /// How shared contacts' cards look: ``SharedContactCard``.
        public var sharedContactCard = SharedContactCardTokens()
        /// How shutter buttons look: ``ShutterButton``.
        public var shutterButton = ShutterButtonTokens()
        /// How theme pickers look: ``ThemePicker``.
        public var themePicker = ThemePickerTokens()
        /// How data tables look: ``DataTable``.
        public var dataTable = DataTableTokens()
        /// How security code cards look: ``SecurityCodeCard``.
        public var securityCodeCard = SecurityCodeCardTokens()
        /// How choice groups look: ``ChoiceGroup``.
        public var choiceGroup = ChoiceGroupTokens()
        /// How payment methods' rows look: ``PaymentMethodRow``.
        public var paymentMethodRow = PaymentMethodRowTokens()
        /// How fact lists look: ``FactList``.
        public var factList = FactListTokens()
        /// How price breakdowns look: ``PriceBreakdown``.
        public var priceBreakdown = PriceBreakdownTokens()
        /// How rating breakdowns look: ``RatingBreakdown``.
        public var ratingBreakdown = RatingBreakdownTokens()
        /// How swatch pickers look: ``SwatchPicker``.
        public var swatchPicker = SwatchPickerTokens()
        /// How filter bars look: ``FilterBar``.
        public var filterBar = FilterBarTokens()
        /// How carousels look: ``Carousel``.
        public var carousel = CarouselTokens()
        /// How quotes look: ``QuoteBlock``.
        public var quoteBlock = QuoteBlockTokens()
        /// How link previews look: ``LinkCard``.
        public var linkCard = LinkCardTokens()
        /// How photo and video thumbnails look: ``MediaThumbnail``.
        public var mediaThumbnail = MediaThumbnailTokens()
        /// How a video's or a piece of audio's controls are laid out and step: ``MediaControls``.
        public var mediaControls = MediaControlsTokens()
        /// How far zoomable images magnify: ``ZoomableImage``.
        public var zoomableImage = ZoomableImageTokens()
        /// How lists people search lay out their title, search and rows: ``OptionSearchList``.
        public var optionSearchList = OptionSearchListTokens()
        /// How the entries of a list of what happened lay out: ``NotificationRow``.
        public var notificationRow = NotificationRowTokens()
        /// How lists of people to choose from lay out their title, the people chosen, their search and their rows:
        /// ``PeoplePicker``.
        public var peoplePicker = PeoplePickerTokens()
        /// How a conversation's row lays out its picture and its words: ``ThreadRow``.
        public var threadRow = ThreadRowTokens()
        /// How a shipment's tracking lays out its parts and its items' photos: ``ShipmentTimeline``.
        public var shipmentTimeline = ShipmentTimelineTokens()
        /// How a product's card lays out its photo, its words and its colours: ``ProductCard``.
        public var productCard = ProductCardTokens()
        /// How a cart's row lays out its photo and its words: ``CartRow``.
        public var cartRow = CartRowTokens()
        /// How a variant picker spaces its dimensions: ``VariantPicker``.
        public var variantPicker = VariantPickerTokens()
        /// How a delivery check spaces its field, its button and its estimate: ``DeliveryCheck``.
        public var deliveryCheck = DeliveryCheckTokens()
        /// How a product's gallery spaces its pages and its strip of small pictures: ``ProductGallery``.
        public var productGallery = ProductGalleryTokens()
        /// How a review's row spaces its parts and draws its photos: ``ReviewRow``.
        public var reviewRow = ReviewRowTokens()
        /// How a facet's section spaces its heading and its control: ``FacetSection``.
        public var facetSection = FacetSectionTokens()
        /// How a deck of cards insets the stamp a drag shows: ``CardStack``.
        public var cardStack = CardStackTokens()
        /// How the bar above a composer spaces its quote and its close button: ``QuoteBar``.
        public var quoteBar = QuoteBarTokens()
        /// How the bar for something still going on spaces its parts: ``OngoingBar``.
        public var ongoingBar = OngoingBarTokens()
        /// How a person's title sizes its avatar and spaces its parts: ``PersonTitle``.
        public var personTitle = PersonTitleTokens()
        /// How a call's tile insets its parts and sizes its avatar: ``ParticipantTile``.
        public var participantTile = ParticipantTileTokens()
        /// How a request's action bar spaces its summary: ``RequestActionBar``.
        public var requestActionBar = RequestActionBarTokens()
        /// How a request's row spaces its parts and sizes its picture: ``RequestRow``.
        public var requestRow = RequestRowTokens()
        /// How a profile's tile pads its words and shapes its photo: ``ProfileTile``.
        public var profileTile = ProfileTileTokens()
        /// How a filter sheet pads and spaces its facets: ``FilterSheet``.
        public var filterSheet = FilterSheetTokens()
        /// How a call's controls space their tiles and fill the ones that answer and end it: ``CallControls``.
        public var callControls = CallControlsTokens()
        /// How a call's grid of people spaces its tiles, sizes your own and the row under someone shown large, and how
        /// small its tiles get before the rest are counted: ``ParticipantGrid``.
        public var participantGrid = ParticipantGridTokens()
        /// How much of a person's card its photos keep, and how it pads and spaces the details under them:
        /// ``ProfileCard``.
        public var profileCard = ProfileCardTokens()
        /// How a voice recording's bar pads and spaces its parts: ``RecordingBar``.
        public var recordingBar = RecordingBarTokens()
        /// A media viewer's bars: their padding and the space between their parts.
        public var mediaViewer = MediaViewerTokens()
        /// A form of preferences: the padding around its facets and the space between them.
        public var preferenceForm = PreferenceFormTokens()
        /// How a composer pads and spaces its parts, and how many lines its field grows to.
        public var composer = ComposerTokens()
        /// How a file's card spaces its symbol, its name and its transfer's control.
        public var fileCard = FileCardTokens()
        /// How an album of photos and videos spaces its tiles.
        public var mediaMosaic = MediaMosaicTokens()
        /// How a poll's card spaces its question, what may be chosen, its options and View votes.
        public var pollCard = PollCardTokens()
        /// How a shared location's card spaces its map, its words, where a live location stands and Stop sharing.
        public var locationCard = LocationCardTokens()
        /// How the card of a person's answer to a question tints its heart.
        public var answerCard = AnswerCardTokens()
        /// How a grid of photos and videos sizes and spaces its tiles.
        public var mediaGrid = MediaGridTokens()
        /// How a grid of photo slots lays out its slots.
        public var photoSlotGrid = PhotoSlotGridTokens()
        /// How a list of offers spaces its parts.
        public var promotionList = PromotionListTokens()
        /// How a slot picker lays out: the space between its days and the shown day's windows.
        public var slotPicker = SlotPickerTokens()
        /// How a question's row lays out: the space between its question, answer and buttons.
        public var questionAnswerRow = QuestionAnswerRowTokens()
        /// How an installment plan picker lays out a plan: the space between its row's lines.
        public var installmentPlanPicker = InstallmentPlanPickerTokens()
        /// How a category tile is drawn: its padding, the space under its picture, the picture's shape.
        public var categoryTile = CategoryTileTokens()
        /// How a strip of photos and videos under a heading sizes and spaces its pictures.
        public var thumbnailStrip = ThumbnailStripTokens()
        /// How a collection's card spaces its words and its covers.
        public var collectionCard = CollectionCardTokens()
        /// How badges move as their count changes: ``Badge``.
        public var badge = BadgeTokens()
        /// How far a list of completions by a field reaches past it before its rows scroll.
        public var completionList = CompletionListTokens()
        /// How a shelf fits its cards into its width: how much of the next card shows.
        public var shelf = ShelfTokens()
        /// How a rail of choices shares its split with the pane beside it.
        public var railSplit = RailSplitTokens()
        /// How large a scan overlay's aim frame is.
        public var scanOverlay = ScanOverlayTokens()
        /// How a celebration overlay's sparkle grows.
        public var celebrationOverlay = CelebrationOverlayTokens()
        /// How watermarks look: how opaque their text is and how far its edge blurs (``SwiftUI/View/watermark(_:)``).
        public var watermark = WatermarkTokens()
        /// How wide step markers are: ``StepMarker``.
        public var stepMarker = StepMarkerTokens()
        /// How thick the filled track is under sliders, scales, capacity gauges and page indicators' bars.
        public var filledTrack = FilledTrackTokens()
        /// How a bundle picker sizes its strip of photos and spaces them.
        public var bundlePicker = BundlePickerTokens()

        /// No overrides: every component keeps the theme's own look.
        public init() {}
    }
}

extension EnvironmentValues {
    /// The component overrides of the part of the app a view is drawn in, nearest last; the theme's own come under
    /// them (``ResolvedTheme/components``).
    @Entry var componentOverrides = Theme.Components()
}

extension View {
    /// Changes how one kind of component looks in this view and everything below it, over the theme's own look and
    /// any overrides above.
    ///
    /// ```swift
    /// FilterBar()
    ///     .componentTokens(\.chip, ChipTokens(shape: .roundedRectangle))
    /// Toolbar()
    ///     .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40]))
    /// ```
    ///
    /// Only the values you give change; nil keeps what's under them. The kit's accessibility rules still apply
    /// afterwards, as ``Theme/Components`` says. It changes nothing VoiceOver reads. It writes to the log under
    /// "ui.theme", at notice, which component it changes where its views appear, and each component whose values
    /// change, back to none included: never the values.
    ///
    /// Don't use it for a change every screen needs: put that in the theme's ``Theme/Components``, so the whole app
    /// takes it from one place.
    ///
    /// - Made of: the environment's component overrides.
    /// - Used by: an app's screens and sections that draw a component their own way.
    ///
    /// - Parameters:
    ///   - component: The component to change, such as `\.chip`.
    ///   - tokens: Its new values.
    public func componentTokens<Tokens>(
        _ component: WritableKeyPath<Theme.Components, Tokens>,
        _ tokens: Tokens
    ) -> some View {
        var overrides = Theme.Components()
        overrides[keyPath: component] = tokens
        return modifier(ComponentTokensModifier(overrides: overrides))
    }
}

private struct ComponentTokensModifier: ViewModifier {
    let overrides: Theme.Components

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .transformEnvironment(\.componentOverrides) { [overrides] above in
                above = above.overridden(by: overrides)
            }
            .onAppear {
                ComponentTokensEvents(log: log).overridden(overrides)
            }
            .onChange(of: overrides) { previous, overrides in
                ComponentTokensEvents(log: log).changed(from: previous, to: overrides)
            }
    }
}

/// What `componentTokens(_:_:)` writes to the log, under the theme's category, "ui.theme": the components a part of
/// the app draws its own way, where its views appear and when that changes; never the values, which are the app's
/// look.
struct ComponentTokensEvents {
    private let log: Log

    /// Events written to `log`, under the theme's category.
    init(log: Log) {
        self.log = log.component(ThemeEvents.category)
    }

    /// `overrides` apply where views appeared.
    func overridden(_ overrides: Theme.Components) {
        for name in overrides.overriddenNames {
            log.notice("overridden component=\(public: name)")
        }
    }

    /// The overrides here changed from `previous` to `overrides`: each component whose tokens differ, whether it's
    /// overridden now, overridden another way, or no longer overridden.
    func changed(from previous: Theme.Components, to overrides: Theme.Components) {
        for name in overrides.names(differingFrom: previous) {
            log.notice("overrideChanged component=\(public: name)")
        }
    }
}
