// swiftlint:disable file_length - one case and one category a component that logs, so it grows with the kit
import Foundation
import NamusKitCore
import NamusKitUITesting
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The kit's views and modifiers that write to the log, each under the category its events declare beside it.
///
/// The list lives with the tests, so the kit's own logging code names no component: ``LogCoverageTests`` draws each
/// one under a log, and checks that this list holds every category the kit's sources declare.
enum LoggedComponent: String, CaseIterable { // swiftlint:disable:this type_body_length - a case for each logger
    /// `.theme(_:)` and `componentTokens(_:_:)`: a theme installed or changed, and the components a part of the app
    /// draws its own way.
    case theme
    /// ``ChipToggleStyle``: a chip turned on or off.
    case chip
    /// ``IconButton``: a tap.
    case iconButton
    /// `.fieldSurface(isFocused:isInvalid:)`: focus and validity.
    case field
    /// ``Banner``: shown, changed, closed.
    case banner
    /// ``EmptyState``: shown and changed.
    case emptyState
    /// The component gallery page: shown.
    case gallery
    /// ``CountdownText`` and ``Countdown``: its phase as it appears, each change of phase, and each announcement.
    case countdown
    /// ``VerificationBadge``: a tap to explain what was checked.
    case verificationBadge
    /// `concealed(_:label:)`: content hidden and shown.
    case concealed
    /// `autoplaysWhenVisible(_:)`: each change in whether a video may play by itself, and why not.
    case autoplay
    /// ``SymbolToggleStyle``: a symbol turned on or off.
    case symbolToggle
    /// ``QRCodeImage``: how drawing a code went.
    case qrCode
    /// ``SelectionMarkToggleStyle``: a checkbox turned on or off.
    case selectionMarkToggle
    /// ``RatingPicker``: a rating changed, given or cleared.
    case ratingPicker
    /// ``PageIndicator``: a page changed, or gone to.
    case pageIndicator
    /// ``StepProgress``: the step a task is at, and a step gone back to.
    case stepProgress
    /// ``StatusTimeline``: the latest step, details shown and hidden, and all its steps shown.
    case statusTimeline
    /// ``ShipmentTimeline``: a problem shown at the stage reached, by its number, and a tap on help.
    case shipmentTimeline
    /// ``SectionHeader``: a tap on its action.
    case sectionHeader
    /// ``ExpandableText``: words shown whole and cut again.
    case expandableText
    /// ``LocationLine``: a tap, with the status it showed.
    case locationLine
    /// ``DisclosureRow`` and ``DisclosureRowStyle``: each time a person opens or closes it.
    case disclosureRow
    /// ``GeneratedAnswerCard``: each phase it shows, a rating chosen, by its place, and Try Again.
    case generatedAnswerCard
    /// ``PromotionTile``: a tap, by its place in the row.
    case promotionTile
    /// ``DeliveryPromiseLine``: how many options it shows, and whether a cut-off shows with them.
    case deliveryPromiseLine
    /// ``QuantityStepper``: steps, removes, a refused step, and each change of the quantity.
    case quantityStepper
    /// ``RangeSlider``: a thumb moved, and where its values settled.
    case rangeSlider
    /// ``ChipGroup``: an option turned on or off, how many are chosen, a refusal at the limit.
    case chipGroup
    /// ``FilterToken``: a filter removed.
    case filterToken
    /// ``SortMenu``: opened, an order chosen, and each change of the order.
    case sortMenu
    /// ``LoadedImage``: loads, failures, a retry, and the fallback without a loader.
    case loadedImage
    /// ``ActionBar``: its actions tapped, a leading action chosen in its menu, its loading, and each action it shows
    /// disabled, with whether it says why.
    case actionBar
    /// `disabledReason(_:)`: a reason a control can't be used, shown under it.
    case disabledReason
    /// ``PhoneField``: taps on its code, its focus and its validity.
    case phoneField
    /// ``FormField`` and ``LabelledInput``: its focus, validity, limit, show and hide, and announcements.
    case formField
    /// ``CooldownButton``: its phase, taps and the announcement that it's ready.
    case cooldownButton
    /// ``Footnote``: "Learn More" tapped, and its sheet shown and dismissed.
    case footnote
    /// ``GatedContent``: shown, changed, its action tapped, and its state announced.
    case gatedContent
    /// ``SponsoredMark``: a tap to explain the placement.
    case sponsoredMark
    /// `confirmsOpeningLinks(_:)`: links asked about, opened, cancelled and refused.
    case linkConfirmation
    /// ``HistogramRow``: a tap, and the app selecting it.
    case histogramRow
    /// ``SwipeActionBar``: a tap, and a button turned on or off.
    case swipeActionBar
    /// ``SearchField``: focus, a search submitted, the words cleared.
    case searchField
    /// ``SearchSuggestionRow``: chosen, filled in, deleted.
    case searchSuggestionRow
    /// `toast(item:edge:duration:content:)`: shown, announced, dismissed, its action used.
    case toast
    /// ``CodeField``: how much is typed, a paste, the code completed or invalid.
    case codeField
    /// ``CopyableText``: a copy.
    case copyableText
    /// ``AddressCard``: chosen, and asked to edit or delete.
    case addressCard
    /// ``CouponField``: Remove tapped, and a code applied or refused; its field writes the checks.
    case couponField
    /// ``NumberPad``: how many digits are entered, a delete, the biometrics key, the code completed or refused.
    case numberPad
    /// ``PollOptionRow``: a tap, and each change of the person's choice.
    case pollOptionRow
    /// ``SuggestionChips``: how many show, and the one chosen.
    case suggestionChips
    /// ``TabStrip``: the tab chosen.
    case tabStrip
    /// ``HoldToConfirmButton``: a hold begun or let go early, and the action confirmed.
    case holdToConfirmButton
    /// ``QuotaMeter``: the band of the allowance it shows, and none left.
    case quotaMeter
    /// ``InlineNotice``: a tap on its action.
    case inlineNotice
    /// ``TypingIndicator``: shown, announced and hidden.
    case typingIndicator
    /// ``ReactionStrip``: a tap on a reaction, and on the rest.
    case reactionStrip
    /// ``ReactionPicker``: a reaction chosen or taken back, and "+".
    case reactionPicker
    /// `previewMenu(isPresented:actions:)`: shown, closed with how, and each action chosen, by its place.
    case previewMenu
    /// ``VoiceClipPlayer``: play, pause, seeks, speeds, and each change of state.
    case voiceClipPlayer
    /// ``TransferOverlay``: each tap, and each change of state.
    case transferOverlay
    /// ``SendButton``: sends, saves, sending later, and what happens to recordings.
    case sendButton
    /// ``JumpButton``: a tap.
    case jumpButton
    /// ``ActionTile``: a tap, and a toggle turned on or off.
    case actionTile
    /// ``CallRow``: a call back, and Info.
    case callRow
    /// ``ThresholdNote``: its threshold reached, and no longer reached.
    case thresholdNote
    /// ``CompletenessCard``: the quarter it shows, and its next step tapped.
    case completenessCard
    /// ``DataTable``: its shape shown and changed, a row tapped and a unit chosen.
    case dataTable
    /// ``PlaceRow``: a place chosen, by its index.
    case placeRow
    /// ``SharedContactCard``: the contact opened, and each action.
    case sharedContactCard
    /// ``SecurityCodeCard``: a changed code shown, a scan, a copy and the code marked verified.
    case securityCodeCard
    /// ``ShutterButton``: photos, and videos started and stopped.
    case shutterButton
    /// ``ThemePicker``: a family and an appearance chosen.
    case themePicker
    /// ``ChoiceGroup``: rows chosen and cleared, the selection, disabled rows shown, and content opened under a chosen
    /// row.
    case choiceGroup
    /// ``OptionSearchList``: how many options it shows, options chosen and cleared, refusals at the limit, "Clear All",
    /// how many are chosen, and a search that finds nothing.
    case optionSearchList
    /// ``NotificationRow``: an entry opened or deleted, its identifier redacted.
    case notificationRow
    /// ``PeoplePicker``: how many people it shows, people chosen, cleared and taken out, refusals at the limit, "Clear
    /// All", how many are chosen, and a search that finds no one.
    case peoplePicker
    /// ``ThreadRow``: a conversation opened, its identifier redacted, and the actions chosen by a swipe, by name or
    /// from its menu.
    case threadRow
    /// ``PermissionPrompt``: the status it shows with and its changes, Continue and Open Settings.
    case permissionPrompt
    /// ``ReportForm``: how many reasons it shows, and how the sheet it's presented in closed; sending, stopping for
    /// details and failing are driven by its tests.
    case reportForm
    /// ``FactList``: all the facts or lines shown.
    case factList
    /// ``PriceBreakdown``: how many lines it shows, and the details hidden or shown.
    case priceBreakdown
    /// ``RatingBreakdown``: a review started.
    case ratingBreakdown
    /// ``SwatchPicker``: swatches chosen, all shown, and the choice.
    case swatchPicker
    /// ``FilterBar``: the filters opened, tokens removed, all cleared, and how many apply.
    case filterBar
    /// ``FacetSection``: each change of a facet's choice, Clear, a toggle facet's switch turned, and a searchable
    /// facet's list showing and going.
    case facetSection
    /// ``Carousel``: each page it settles on, and the pages people swipe to; where it moves on by itself, whether it
    /// does, and each Pause and Play.
    case carousel
    /// ``QuoteBlock``: a tap that jumps to the original.
    case quoteBlock
    /// ``LinkCard``: a tap that opens the link, and a preview removed.
    case linkCard
    /// ``MediaThumbnail``: a photo or video opened.
    case mediaThumbnail
    /// ``MediaControls``: play, pause and try again, seeks, mute and picture in picture, and playback that failed.
    case mediaControls
    /// ``ZoomableImage``: shown and closed, and the zooms people make.
    case zoomableImage
    /// ``ProductCard``: appeared and opened, saved, added, its quantity in the cart changed and explained, with how,
    /// and the app's menu items chosen.
    case productCard
    /// ``CartRow``: saved for later, moved to the cart and removed, its options tapped to change them, the app's
    /// actions chosen and its extras removed by their places, or chosen with its checkbox in the cart; a line that
    /// can't be bought, a changed price, what stops a line being ordered, the app's words about its limit. A line of an
    /// order writes only what stops it being ordered; the ``ChoiceGroup`` it's chosen in writes the choice.
    case cartRow
    /// ``VariantPicker``: options chosen and cleared, unavailable ones, the size chart, and what's missing.
    case variantPicker
    /// ``DeliveryCheck``: Change, and each check's outcome; its field writes the checks; never the code.
    case deliveryCheck
    /// ``CheckedField``: a submit, a value taken or refused, with the kind of problem, and a check that threw.
    case checkedField
    /// ``ProductGallery``: small pictures tapped, videos and models asked for, and the photos shown full screen and
    /// closed.
    case productGallery
    /// ``Turntable``: its frames loaded, by the band of their count, after too many given, and each turn, once for
    /// each drag or swipe.
    case turntable
    /// ``ReviewRow``: Helpful turned on and off, photos opened, videos asked for and reports, with the review redacted.
    case reviewRow
    /// ``CardStack``: each swipe and undo, with how and the card redacted, a drag's start, arming and return, asks for
    /// more, and the deck emptied.
    case cardStack
    /// ``QuoteBar``: its close, with what the bar was for.
    case quoteBar
    /// ``OngoingBar``: its showing, a tap that returns, and the stop.
    case ongoingBar
    /// ``PersonTitle``: a tap.
    case personTitle
    /// ``RequestActionBar``: where the request stands, taps on its actions by name, a decline confirmed or cancelled;
    /// performing and failing are driven by its tests.
    case requestActionBar
    /// ``RequestRow``: the row opened, and actions tapped by name, a decline confirmed or cancelled, each with the
    /// person's identifier, redacted; failing is driven by its tests.
    case requestRow
    /// ``ProfileTile``: a tap that opens it, the profile redacted.
    case profileTile
    /// ``SafetyMenu``: actions chosen, a block confirmed, cancelled, completed and failed, by name.
    case safetyMenu
    /// ``OverflowMenu``: each item chosen, by its place.
    case overflowMenu
    /// ``FilterSheet``: its showing, with how many facets, the choice applied and cleared, each count, and none found.
    case filterSheet
    /// ``PreferenceForm``: its showing, with how many facets, each Must match switch turned, redacted, and each save
    /// tapped, kept or failed.
    case preferenceForm
    /// ``ProfilePhotoGallery``: a tap on a photo's half, with its side.
    case profilePhotoGallery
    /// ``ProfileSection``: a request for its hidden facts, with how many are hidden.
    case profileSection
    /// ``CallControls``: controls tapped and toggles turned, by name, a place chosen for the sound, by position, and
    /// the controls hiding and showing again.
    case callControls
    /// ``ParticipantGrid``: how it arranges the people, with how many tiles, a person shown large, by position, and
    /// everyone shown again, and the corner your tile moves to.
    case participantGrid
    /// ``ProfileCard``: its appearing, and each tap that opens the whole profile, with the profile redacted.
    case profileCard
    /// ``RecordingBar``: its phase as it shows and changes, and each button, Send with a band of the length.
    case recordingBar
    /// ``Composer``: its field's focus, Attach, Camera, its accessory and recording shown, and read only.
    case composer
    /// ``Bubble``: its side and place in its run as it appears, Try Again, a tap on its quote, and each reply.
    case bubble
    /// ``OfferCard``: the offer's state as it shows, and each answer, by its step.
    case offerCard
    /// `offerEntry(isPresented:step:currencyCode:suggested:onSend:)`: shown, each Send, an amount refused, sent or
    /// failed, and how it closed.
    case offerEntry
    /// ``FileCard``: a tap that opens the file.
    case fileCard
    /// ``MediaMosaic``: a tap on a tile, with its position.
    case mediaMosaic
    /// ``PollCard``: votes and votes taken back, with the option's place, View Votes, and whether results show.
    case pollCard
    /// ``LocationCard``: where its sharing stands as it appears and changes, a tap that opens it, and Stop Sharing.
    case locationCard
    /// ``MediaViewer``: shown and closed, with how, the pages it rests on, the bars hidden and shown, a gallery's small
    /// pictures tapped, and actions by their kind.
    case mediaViewer
    /// ``VerificationList``: how many checks are verified as it appears and changes, and each tap to verify.
    case verificationList
    /// ``FindBar``: how many matches there are, in bands, and each step, with how it was asked for.
    case findBar
    /// ``VoiceSearchOverlay``: each phase it shows, a denial, and Stop, Close, Try Again and a language chosen.
    case voiceSearchOverlay
    /// ``MatchBreakdown``: a person hiding or showing the criteria.
    case matchBreakdown
    /// ``AnswerCard``: a like given or taken back, and a tap on Comment.
    case answerCard
    /// ``CelebrationOverlay``: showing, with how many faces, going, and each action, with how the second was asked for.
    case celebrationOverlay
    /// ``completionList(isPresented:items:edge:onChoose:row:)``: how many rows show, and each choice, with its source.
    case completionList
    /// ``MediaGrid``: each section's heading as it shows, a request for more, and each item opened or ticked, by its
    /// place.
    case mediaGrid
    /// ``ScanOverlay``: the phase it shows, as it appears and changes, a thing found chosen, by its place, and Try
    /// Again.
    case scanOverlay
    /// ``PhotoSlotGrid``: the slot that adds tapped, and each photo removed, moved, made the main one, hidden or shown,
    /// or tried again, by its slot; each failed upload.
    case photoSlotGrid
    /// ``PromotionList``: Show All, with how many offers it revealed, and View Terms, Apply and Remove, by the offer's
    /// place; an Apply that failed, with its place and the error.
    case promotionList
    /// ``SlotPicker``: the day a person shows and the window they choose, by their places, and a full one chosen.
    case slotPicker
    /// ``BundlePicker``: a row put in the bundle or taken out, by its place, and Add, with how many items it adds.
    case bundlePicker
    /// ``QuestionAnswerRow``: Helpful on or off, See All, Answer and Report, each with the question redacted.
    case questionAnswerRow
    /// ``InstallmentPlanPicker``: the plan chosen, by its payments, and how many show as not to be chosen.
    case installmentPlanPicker
    /// ``CategoryTile``: a person opening it, available or not.
    case categoryTile
    /// ``ThumbnailStrip``: each picture opened, by its place, and See All.
    case thumbnailStrip
    /// ``CollectionCard``: a person opening it and sharing it.
    case collectionCard
    /// ``AddressForm``: that it shows, each part in error and each part edited, by the part.
    case addressForm
    /// ``ReviewComposer``: that it shows, each part in error and each part edited, by the part.
    case reviewComposer
    /// ``ProviderCard``: each of the app's actions chosen, by its place.
    case providerCard
    /// ``DealCard``: opened, and its phase as it changes.
    case dealCard
    /// ``BidPanel``: a suggestion chosen, the bid placed, confirmed, cancelled, refused or failing, and the standing
    /// and reserve as they change.
    case bidPanel
    /// ``CaptureControls``: shown and dismissed, the flash chosen, Close, Flip and a recent capture opened.
    case captureControls
    /// ``StoryViewer``: each story and item it shows, a person's moves and swipes, pausing, and how it closed.
    case storyViewer
    /// ``OrderRow``: a person opening the order, and each of the app's actions chosen, by its place.
    case orderRow
    /// ``BidHistoryList``: how many bids it shows, as it appears and as that changes, and that it went.
    case bidHistoryList
    /// ``Shelf``: what it shows, with a band of how many cards, a failure shown, See All, Try Again, and a scroll to
    /// its last card.
    case shelf
    /// ``StoredBalanceRow``: a person turning it on or off, and a balance shown that can't be used.
    case storedBalanceRow
    /// ``RailSplit``: a person's choice and Try Again, by place, and a failed pane shown.
    case railSplit
    /// ``ListingRow``: a person's add and opening of the provider, by the row's place.
    case listingRow
    /// ``LocationPicker``: the address chosen, by its place, locate and Open Settings, the location turned off, and
    /// each code's check, by whether the app accepted it.
    case locationPicker
    /// ``ListTemplate``: its phase, a failure shown, pulls and requests for more, and how many rows it shows.
    case listTemplate
    /// ``GridTemplate``: its phase, a failure shown, pulls and requests for more, and how many columns it lays out.
    case gridTemplate
    /// ``DetailTemplate``: its phase, a failure shown, pulls, and each section the first time it comes into view.
    case detailTemplate
    /// ``StepFlowTemplate``: its phase, each move between steps, and each try to go on from a step that won't let it.
    case stepFlowTemplate
    /// ``InfoTemplate``: its phase, a failure shown, pulls, and each section the first time it comes into view.
    case infoTemplate
    /// ``SettingsTemplate``: its phase, a failure shown, each tap on a row, and how many rows a search found.
    case settingsTemplate
    /// ``FormTemplate``: its phase, each tap on Save, a save stopped by fields in error, how a save ended, and the
    /// answer to leaving with unsaved changes.
    case formTemplate
    /// ``SearchTemplate``: its phase, each step of the search, each scope chosen, and each result opened.
    case searchTemplate
    /// ``OutcomeTemplate``: its phase, its status as it's first shown and changes, and each refresh while pending.
    case outcomeTemplate
    /// ``SignInTemplate``: its phase, each step it shows, each submit, each refusal with its reason, and each failure.
    case signInTemplate
    /// ``CallTemplate``: its phase as it appears and goes, each phase of the call, and the call made small and full.
    case callTemplate
    /// ``DiscoveryTemplate``: its phase, a failure shown, and the stack emptied.
    case discoveryTemplate
    /// ``ConversationTemplate``: its phase, a failure shown, each ask for older items, leaving the newest item and
    /// coming back to it, and each jump.
    case conversationTemplate
    /// ``OnboardingTemplate``: its phase as it appears and goes, each page it shows, a skip and completing.
    case onboardingTemplate
    /// ``LockTemplate``: its phase as it appears and goes, locking, each tap to unlock and each unlock, each refusal,
    /// by its method, and each failure.
    case lockTemplate
    /// ``ShareCodeTemplate``: its phase as it appears and goes, each tap on share or scan, each reset confirmed, and
    /// each reset that failed.
    case shareCodeTemplate
    /// ``MediaSendTemplate``: its phase as it appears and goes, each option changed, each item removed, and each send.
    case mediaSendTemplate
    /// ``PlacePickerTemplate``: its phase as it appears and goes, each place chosen, by its list, each live length
    /// chosen, and each recentre.
    case placePickerTemplate
    /// ``TabbedTemplate``: its phase as it appears and goes, and its header folding and its held bar coming in.
    case tabbedTemplate
    /// ``PagedFeedTemplate``: its phase as it appears and goes, each page it settles on, its pinned sheet opened, and
    /// the sound turned off or on.
    case pagedFeedTemplate
    /// ``SheetTemplate``: the detent it opens at as it shows, and how it closed as it goes.
    case sheetTemplate
    /// ``CategoryBrowserTemplate``: its phase, loaded or offline, as it appears and goes.
    case categoryBrowserTemplate
    /// ``CameraTemplate``: its phase as it appears and goes, its mode as it shows and changes, a camera it can't use,
    /// and how many results, in bands.
    case cameraTemplate
    /// ``LiveStreamTemplate``: its phase as it appears and goes, the stream's phase as it shows and changes, each
    /// product opened and each reminder turned on or off.
    case liveStreamTemplate
    /// The pages' shell: a page and its state as it appears and goes, and each state and look it switches to.
    case page
    /// ``TipCardStyle``: each tip shown, its identifier redacted, each action tapped, by its place, and a tip closed.
    case tip

    /// The category its entries carry, as its events declare it.
    var category: String {
        switch self {
        case .theme: ThemeEvents.category
        case .chip: ChipToggle.category
        case .iconButton: IconButtonEvents.category
        case .field: FieldEvents.category
        case .banner: BannerEvents.category
        case .emptyState: EmptyStateEvents.category
        case .gallery: GalleryEvents.category
        case .countdown: CountdownEvents.category
        case .verificationBadge: VerificationBadgeEvents.category
        case .concealed: ConcealedEvents.category
        case .autoplay: AutoplayEvents.category
        case .symbolToggle: SymbolToggle.category
        case .qrCode: QRCodeEvents.category
        case .selectionMarkToggle: SelectionMarkToggle.category
        case .ratingPicker: RatingPickerEvents.category
        case .pageIndicator: PageIndicatorEvents.category
        case .stepProgress: StepProgressEvents.category
        case .statusTimeline: StatusTimelineEvents.category
        case .shipmentTimeline: ShipmentTimelineEvents.category
        case .sectionHeader: SectionHeaderEvents.category
        case .expandableText: ExpandableTextEvents.category
        case .locationLine: LocationLineEvents.category
        case .disclosureRow: DisclosureRowEvents.category
        case .generatedAnswerCard: GeneratedAnswerCardEvents.category
        case .promotionTile: PromotionTileEvents.category
        case .deliveryPromiseLine: DeliveryPromiseLineEvents.category
        case .quantityStepper: QuantityStepperEvents.category
        case .rangeSlider: RangeSliderEvents.category
        case .chipGroup: ChipGroupEvents.category
        case .filterToken: FilterTokenEvents.category
        case .sortMenu: SortMenuEvents.category
        case .loadedImage: LoadedImageEvents.category
        case .actionBar: ActionBarEvents.category
        case .disabledReason: DisabledReasonEvents.category
        case .phoneField: PhoneFieldEvents.category
        case .formField: FormFieldEvents.category
        case .cooldownButton: CooldownButtonEvents.category
        case .footnote: FootnoteEvents.category
        case .gatedContent: GatedContentEvents.category
        case .sponsoredMark: SponsoredMarkEvents.category
        case .linkConfirmation: LinkConfirmationEvents.category
        case .histogramRow: HistogramRowEvents.category
        case .swipeActionBar: SwipeActionBarEvents.category
        case .searchField: SearchFieldEvents.category
        case .searchSuggestionRow: SearchSuggestionRowEvents.category
        case .toast: ToastEvents.category
        case .codeField: CodeFieldEvents.category
        case .copyableText: CopyableTextEvents.category
        case .addressCard: AddressCardEvents.category
        case .couponField: CouponFieldEvents.category
        case .numberPad: NumberPadEvents.category
        case .pollOptionRow: PollOptionRowEvents.category
        case .suggestionChips: SuggestionChipsEvents.category
        case .tabStrip: TabStripEvents.category
        case .holdToConfirmButton: HoldToConfirmButtonEvents.category
        case .quotaMeter: QuotaMeterEvents.category
        case .inlineNotice: InlineNoticeEvents.category
        case .typingIndicator: TypingIndicatorEvents.category
        case .reactionStrip: ReactionStripEvents.category
        case .reactionPicker: ReactionPickerEvents.category
        case .previewMenu: PreviewMenuEvents.category
        case .voiceClipPlayer: VoiceClipPlayerEvents.category
        case .transferOverlay: TransferOverlayEvents.category
        case .sendButton: SendButtonEvents.category
        case .jumpButton: JumpButtonEvents.category
        case .actionTile: ActionTileEvents.category
        case .callRow: CallRowEvents.category
        case .thresholdNote: ThresholdNoteEvents.category
        case .completenessCard: CompletenessCardEvents.category
        case .dataTable: DataTableEvents.category
        case .placeRow: PlaceRowEvents.category
        case .sharedContactCard: SharedContactCardEvents.category
        case .securityCodeCard: SecurityCodeCardEvents.category
        case .shutterButton: ShutterButtonEvents.category
        case .themePicker: ThemePickerEvents.category
        case .choiceGroup: ChoiceGroupEvents.category
        case .optionSearchList: OptionSearchListEvents.category
        case .notificationRow: NotificationRowEvents.category
        case .peoplePicker: PeoplePickerEvents.category
        case .threadRow: ThreadRowEvents.category
        case .permissionPrompt: PermissionPromptEvents.category
        case .reportForm: ReportFormEvents.category
        case .factList: FactListEvents.category
        case .priceBreakdown: PriceBreakdownEvents.category
        case .ratingBreakdown: RatingBreakdownEvents.category
        case .swatchPicker: SwatchPickerEvents.category
        case .filterBar: FilterBarEvents.category
        case .facetSection: FacetSectionEvents.category
        case .carousel: CarouselEvents.category
        case .quoteBlock: QuoteBlockEvents.category
        case .linkCard: LinkCardEvents.category
        case .mediaThumbnail: MediaThumbnailEvents.category
        case .mediaControls: MediaControlsEvents.category
        case .zoomableImage: ZoomableImageEvents.category
        case .productCard: ProductCardEvents.category
        case .cartRow: CartRowEvents.category
        case .variantPicker: VariantPickerEvents.category
        case .deliveryCheck: DeliveryCheckEvents.category
        case .checkedField: CheckedFieldEvents.category
        case .productGallery: ProductGalleryEvents.category
        case .turntable: TurntableEvents.category
        case .reviewRow: ReviewRowEvents.category
        case .cardStack: CardStackEvents.category
        case .quoteBar: QuoteBarEvents.category
        case .ongoingBar: OngoingBarEvents.category
        case .personTitle: PersonTitleEvents.category
        case .requestActionBar: RequestActionBarEvents.category
        case .requestRow: RequestRowEvents.category
        case .profileTile: ProfileTileEvents.category
        case .safetyMenu: SafetyMenuEvents.category
        case .overflowMenu: OverflowMenuEvents.category
        case .filterSheet: FilterSheetEvents.category
        case .preferenceForm: PreferenceFormEvents.category
        case .profilePhotoGallery: ProfilePhotoGalleryEvents.category
        case .profileSection: ProfileSectionEvents.category
        case .callControls: CallControlsEvents.category
        case .participantGrid: ParticipantGridEvents.category
        case .profileCard: ProfileCardEvents.category
        case .recordingBar: RecordingBarEvents.category
        case .composer: ComposerEvents.category
        case .bubble: BubbleEvents.category
        case .offerCard: OfferCardEvents.category
        case .offerEntry: OfferEntryEvents.category
        case .fileCard: FileCardEvents.category
        case .mediaMosaic: MediaMosaicEvents.category
        case .pollCard: PollCardEvents.category
        case .locationCard: LocationCardEvents.category
        case .mediaViewer: MediaViewerEvents.category
        case .verificationList: VerificationListEvents.category
        case .findBar: FindBarEvents.category
        case .voiceSearchOverlay: VoiceSearchOverlayEvents.category
        case .matchBreakdown: MatchBreakdownEvents.category
        case .answerCard: AnswerCardEvents.category
        case .celebrationOverlay: CelebrationOverlayEvents.category
        case .completionList: CompletionListEvents.category
        case .mediaGrid: MediaGridEvents.category
        case .photoSlotGrid: PhotoSlotGridEvents.category
        case .scanOverlay: ScanOverlayEvents.category
        case .promotionList: PromotionListEvents.category
        case .slotPicker: SlotPickerEvents.category
        case .bundlePicker: BundlePickerEvents.category
        case .questionAnswerRow: QuestionAnswerRowEvents.category
        case .installmentPlanPicker: InstallmentPlanPickerEvents.category
        case .categoryTile: CategoryTileEvents.category
        case .thumbnailStrip: ThumbnailStripEvents.category
        case .collectionCard: CollectionCardEvents.category
        case .addressForm: AddressFormEvents.category
        case .reviewComposer: ReviewComposerEvents.category
        case .providerCard: ProviderCardEvents.category
        case .dealCard: DealCardEvents.category
        case .bidPanel: BidPanelEvents.category
        case .captureControls: CaptureControlsEvents.category
        case .storyViewer: StoryViewerEvents.category
        case .orderRow: OrderRowEvents.category
        case .bidHistoryList: BidHistoryListEvents.category
        case .shelf: ShelfEvents.category
        case .storedBalanceRow: StoredBalanceRowEvents.category
        case .railSplit: RailSplitEvents.category
        case .listingRow: ListingRowEvents.category
        case .locationPicker: LocationPickerEvents.category
        case .listTemplate: ListTemplateEvents.category
        case .gridTemplate: GridTemplateEvents.category
        case .detailTemplate: DetailTemplateEvents.category
        case .stepFlowTemplate: StepFlowTemplateEvents.category
        case .infoTemplate: InfoTemplateEvents.category
        case .settingsTemplate: SettingsTemplateEvents.category
        case .formTemplate: FormTemplateEvents.category
        case .searchTemplate: SearchTemplateEvents.category
        case .outcomeTemplate: OutcomeTemplateEvents.category
        case .signInTemplate: SignInTemplateEvents.category
        case .callTemplate: CallTemplateEvents.category
        case .discoveryTemplate: DiscoveryTemplateEvents.category
        case .conversationTemplate: ConversationTemplateEvents.category
        case .onboardingTemplate: OnboardingTemplateEvents.category
        case .lockTemplate: LockTemplateEvents.category
        case .shareCodeTemplate: ShareCodeTemplateEvents.category
        case .mediaSendTemplate: MediaSendTemplateEvents.category
        case .placePickerTemplate: PlacePickerTemplateEvents.category
        case .tabbedTemplate: TabbedTemplateEvents.category
        case .pagedFeedTemplate: PagedFeedTemplateEvents.category
        case .sheetTemplate: SheetTemplateEvents.category
        case .categoryBrowserTemplate: CategoryBrowserTemplateEvents.category
        case .cameraTemplate: CameraTemplateEvents.category
        case .liveStreamTemplate: LiveStreamTemplateEvents.category
        case .page: PageEvents.category
        case .tip: TipCardEvents.category
        }
    }
}

/// The categories the logging components write under.
struct LoggedComponentTests {
    @Test("Each component writes under \"ui.\" and its name, in lower case", arguments: LoggedComponent.allCases)
    func categories(component: LoggedComponent) {
        let sink = InMemoryLogSink()
        Log(category: "app", sink: sink, minimumLevel: .warning).component(component.category).error("probe")
        #expect(sink.entries.map(\.category) == [component.category])
        #expect(component.category.wholeMatch(of: #/ui\.[a-z]+(-[a-z]+)*/#) != nil)
    }

    @Test("The components listed here are every one whose events declare a category in the kit's sources")
    func everyCategoryIsListed() throws {
        let listed = LoggedComponent.allCases.map(\.category)
        #expect(Set(listed).count == listed.count)
        #expect(try KitSources.declaredCategories() == Set(listed))
    }
}
