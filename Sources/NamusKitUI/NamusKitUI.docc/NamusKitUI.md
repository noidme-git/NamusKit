# ``NamusKitUI``

A design system for SwiftUI apps: switchable themes made from a brand, surfaces by role, and accessible components.

## Overview

An app describes itself in a ``Brand``: an accent colour, its status colours, neutral or tinted surfaces, and its
type. A ``Theme`` works out the rest: a palette for light and dark, at standard and increased contrast, in which every
text colour reads on every surface at WCAG AA (AAA with Increase Contrast). A colour that already reads is kept
exactly; any other keeps its hue and moves only its lightness. An app with a designer's own colours makes its theme
from palettes drawn by hand instead, with
``Theme/init(typography:surfaces:corners:borders:elevation:density:sizes:layout:opacities:motion:haptics:components:palette:)``,
and checks the theme with ``Theme/verify(overrides:)``.

A theme decides every other visual choice too: what each kind of surface is drawn with (Liquid Glass, an opaque
surface at a height, a system material, or only an edge), corners, borders, elevation, density, the sizes and
opacities controls share, how screens are laid out at each width, motion, haptics, and how each kind of component
differs from the standard look.
Six families ship, each made from a brand: ``Theme/glass``, the default, ``Theme/solid``, ``Theme/elevated``,
``Theme/outlined``, ``Theme/immersive`` and ``Theme/highContrast``. Views ask for a ``SurfaceRole`` with
`surface(_:isSelected:isFocused:isInvalid:isInteractive:)`, never for a material, so every view follows the theme.
See <doc:Themes>.

The components read the theme from the environment, follow Dynamic Type through the system's text styles, name
themselves to VoiceOver and Voice Control, take taps over Apple's minimum area, and lay out from the leading edge, so
they mirror in right-to-left languages. Each says in its documentation what VoiceOver reads of it. The theme applies
the accessibility settings once for all of them: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate
Without Color and Dynamic Type.

Templates lay out whole screens from slots the app fills: ``ListTemplate``, ``GridTemplate``, ``SearchTemplate``,
``DetailTemplate``, ``InfoTemplate``, ``StepFlowTemplate``, ``SettingsTemplate`` and ``FormTemplate``. Each draws the
``ContentPhase`` the app gives it (placeholders while loading, the app's empty and failure content, and while offline
the content it last had under a bar that says so) and lays its columns out with the theme's ``Theme/Layout``: one column
on a phone and at accessibility text sizes, a side column beside the main one on a wide screen. Others take the screen
for one purpose: ``OutcomeTemplate`` says how something people asked for went, by its ``OutcomeStatus``,
``SignInTemplate`` signs people in with an identifier and a code, ``CallTemplate`` lays out a call over its video,
``DiscoveryTemplate`` lays out a deck of cards people swipe through, ``ConversationTemplate`` keeps a
conversation's timeline at its newest item, ``OnboardingTemplate`` pages through what an app shows people before
they start, ``LockTemplate`` covers an app while it's locked, ``ShareCodeTemplate`` shares a code to scan and its
link, ``MediaSendTemplate`` lays out photos and videos full screen with a caption before they're sent,
``PlacePickerTemplate`` lays out the app's map over a panel of places to send, ``SheetTemplate`` draws a sheet
over the screen with a title, Close and a bar, at the ``SheetDetent``s the app chooses,
``CategoryBrowserTemplate`` lays out an app's categories in a rail beside the chosen one's pane,
``CameraTemplate`` frames the app's camera with its controls and results, by its ``CameraMode``, and
``LiveStreamTemplate`` frames the app's stream with its header, pinned product and chat, by its ``StreamPhase``.
``LiveProgressTemplate`` draws something on its way in each of a Live Activity's layouts.

The components write what people do with them, what they show and what fails to NamusKitCore's `Log`, once an app
gives them one with `log(_:)`, and never the text the app gave them. See <doc:Logging>.

The kit depends only on NamusKitCore, for its `Log`, on iOS 26 and macOS 26.

### Getting started

Make a theme from your brand once, and install it at the root of each scene:

```swift
@main
struct ExampleApp: App {
    private let theme = Theme.glass(brand: Brand(accent: 0x6B4FD8, typography: Typography(design: .rounded)))

    var body: some Scene {
        WindowGroup {
            ContentView().theme(theme)
        }
    }
}
```

Draw with the resolved theme's palette, spacing, motion and surfaces: ``ResolvedTheme`` is the theme with the
accessibility settings where it's drawn applied, and the palette's colours follow the appearance they're drawn in:

```swift
struct Summary: View {
    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Text("Storage").textRole(.headline)
            Text("12 GB of 64 GB used").textRole(.secondary)
        }
        .padding(theme.spacing.large)
        .surface(.card)
    }
}
```

Use the components and styles:

```swift
Button("Continue") { next() }
    .buttonStyle(.primary)

IconButton("Share", systemImage: "square.and.arrow.up", style: .floating) { share() }

ListRow(contact.name, subtitle: Text(contact.status)) {
    Avatar(contact.name, colorSeed: contact.id)
} trailing: {
    Badge(count: contact.unread)
}

Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)

EmptyState("No Messages", systemImage: "tray", description: Text("New messages appear here."))
```

Put floating controls on the floating surface, which the glass family draws as Liquid Glass, and check your theme in
your own tests:

```swift
Button("Done") { finish() }
    .buttonStyle(.floating(tint: .accent))

#expect(Theme.glass(brand: brand).verify().isEmpty)
```

### Words

Every component takes its words as SwiftUI's own views do. Its title, or its name for VoiceOver, comes first and
unlabelled: a `LocalizedStringKey`, looked up in the app's main bundle; a `LocalizedStringResource`, from any bundle,
such as a package's own `#bundle`; or a string shown as it is, such as a person's name. Each also takes a `Text`,
for a title that's formatted or styled, except an avatar, whose initials come from its name as a string. Any further
words are labelled `Text` values: a row's `subtitle:`, an empty state's `description:` (as `ContentUnavailableView`
calls it) and a banner's `message:` (as TipKit's tips call it).

```swift
ListRow("Wi-Fi")                                               // the app's own string
ListRow(LocalizedStringResource("Storage", bundle: #bundle))  // a package's string
ListRow(contact.name)                                          // shown as it is
ListRow(Text(lastSeen, style: .relative))                      // formatted
```

The kit's own few words, such as the name of a banner's close button, a badge's count above its maximum, a stock status
or a price of zero, are in its String Catalog, in English, Hindi, Tamil and Telugu. So are a verification badge's words
for the kit's kinds, such as "Photo verified", and its hint, "Shows what was checked", and what VoiceOver hears of
placeholders: "Loading", "Couldn't load" and "Hidden", what it hears of a progress ring that can't say how far it's
gone, "In progress", what it hears of a segmented ring, such as "3 new" or "All seen", the actions offered in place of
gestures: "Move to top left" and the other corners, and "Copy" on a QR code, the hint on a control people press and
hold, "Choose it from the actions; a double tap does nothing", and the other name Voice Control answers to for a
banner's close button, "Dismiss". Other components add theirs: a price that's "Unavailable", "Rated 4.3 out of 5"
and "1,204 ratings", "No ratings yet", a stepper's "Quantity", "Decrease quantity", "Increase quantity" and "Remove", a
range slider's "Price, minimum" and "Price, maximum", a chip group's "3 of 5" and "You can choose up to 5", a filter's
"Remove filter Red", "Sort", "Tries loading it again", "Try Again" and "Still couldn't load".
A word that holds a count has a form for one and a form for several in each language, and so does a count with its
total, by its count: "1 of 6 digits entered" and "2 of 6 digits entered" may read differently.
To add a language, add it to every word in `Sources/NamusKitUI/Resources/Localizable.xcstrings`; the tests check that
every word has the same languages, and the release gate (CONTRIBUTING.md) that a speaker has reviewed each one.

### Keeping views still

A theme is one reference to palettes and fonts made once, plus a few small values for its parts, and two themes that
draw the same are equal (the same parts, the same type and the same colours in every appearance, as two themes from
equal brands have), so a root that updates often hands down equal values and nothing below it is drawn again. Build a
theme once (a `static let` or `@State`), not in a view's `body`. Views read it through `\.resolvedTheme`, made from
`\.theme`, which only `.theme(_:)` sets, and the accessibility settings; it stays equal while neither changes.

## Topics

The kit's parts are grouped by level, as its folders are. An atom is the smallest view: one text, symbol, image, shape
or surface, line, dot or track. Beneath the atoms, in the same folder, are the foundations: the theme and its parts,
tokens, colour, and the styles, behaviours and layout that add no part of their own. A molecule is two or more atoms as
one unit, and an organism is built from molecules, with or without atoms. Each part's documentation ends with what
it's made of and what uses it.

### Essentials

- <doc:Themes>
- <doc:CustomisingOneComponent>
- <doc:Logging>
- <doc:Values>
- <doc:Pages>

### Atoms: themes

- ``Theme``
- ``ResolvedTheme``
- ``Brand``
- ``Typography``
- ``Palette``
- ``ToneColors``
- ``Tone``
- ``Appearance``
- ``SwiftUI/View/theme(_:)``

### Atoms: theme parts

- ``Theme/Surfaces``
- ``Theme/SurfaceMaterial``
- ``Theme/MaterialThickness``
- ``Theme/Corners``
- ``Theme/ControlShape``
- ``Theme/Borders``
- ``Theme/BorderWidth``
- ``Theme/Elevation``
- ``SurfaceShadow``
- ``Theme/Density``
- ``Theme/Sizes``
- ``Theme/ControlPadding``
- ``Theme/Layout``
- ``Theme/LayoutMetrics``
- ``Theme/WidthClass``
- ``Theme/Opacities``
- ``Theme/MotionStyle``
- ``Theme/Haptics``
- ``Theme/HapticEvent``
- ``Theme/Family``
- ``Theme/Problem``

### Atoms: component tokens

- ``Theme/Components``
- ``ChipTokens``
- ``IconButtonTokens``
- ``BubbleTokens``
- ``RatingPickerTokens``
- ``PageIndicatorTokens``
- ``TagListTokens``
- ``CountdownTokens``
- ``StepProgressTokens``
- ``StatusTimelineTokens``
- ``ShipmentTimelineTokens``
- ``SectionHeaderTokens``
- ``ExpandableTextTokens``
- ``FactRowTokens``
- ``PriceLabelTokens``
- ``RatingIndicatorTokens``
- ``QuantityStepperTokens``
- ``RangeSliderTokens``
- ``ChipGroupTokens``
- ``FilterTokenTokens``
- ``SortMenuTokens``
- ``LoadedImageTokens``
- ``EmptyStateTokens``
- ``ActionBarTokens``
- ``PhoneFieldTokens``
- ``FormFieldTokens``
- ``CooldownButtonTokens``
- ``FootnoteTokens``
- ``FeatureRowTokens``
- ``GatedContentTokens``
- ``SponsoredMarkTokens``
- ``HistogramRowTokens``
- ``SwipeActionBarTokens``
- ``SearchFieldTokens``
- ``SearchSuggestionRowTokens``
- ``ToastTokens``
- ``CodeFieldTokens``
- ``CopyableTextTokens``
- ``AddressCardTokens``
- ``AvatarPresenceTokens``
- ``AvatarEditableTokens``
- ``AvatarRingTokens``
- ``AvatarStackTokens``
- ``CouponFieldTokens``
- ``PollOptionRowTokens``
- ``ReceiptRowTokens``
- ``HoldToConfirmButtonTokens``
- ``NumberPadTokens``
- ``SuggestionChipsTokens``
- ``QuotaMeterTokens``
- ``TimestampLineTokens``
- ``InlineNoticeTokens``
- ``TypingIndicatorTokens``
- ``ReactionStripTokens``
- ``ReactionPickerTokens``
- ``VoiceClipPlayerTokens``
- ``TransferOverlayTokens``
- ``SendButtonTokens``
- ``JumpButtonTokens``
- ``ActionTileTokens``
- ``CallHeaderTokens``
- ``CallRowTokens``
- ``ScaleIndicatorTokens``
- ``ThresholdNoteTokens``
- ``CompletenessCardTokens``
- ``PlaceRowTokens``
- ``SharedContactCardTokens``
- ``ShutterButtonTokens``
- ``ThemePickerTokens``
- ``DataTableTokens``
- ``SecurityCodeCardTokens``
- ``ChoiceGroupTokens``
- ``PaymentMethodRowTokens``
- ``FactListTokens``
- ``PriceBreakdownTokens``
- ``RatingBreakdownTokens``
- ``SwatchPickerTokens``
- ``FilterBarTokens``
- ``CarouselTokens``
- ``QuoteBlockTokens``
- ``LinkCardTokens``
- ``MediaThumbnailTokens``
- ``MediaControlsTokens``
- ``ZoomableImageTokens``
- ``OptionSearchListTokens``
- ``NotificationRowTokens``
- ``PeoplePickerTokens``
- ``ThreadRowTokens``
- ``ProductCardTokens``
- ``CartRowTokens``
- ``VariantPickerTokens``
- ``DeliveryCheckTokens``
- ``ProductGalleryTokens``
- ``ReviewRowTokens``
- ``FacetSectionTokens``
- ``CardStackTokens``
- ``QuoteBarTokens``
- ``OngoingBarTokens``
- ``PersonTitleTokens``
- ``ParticipantTileTokens``
- ``RequestActionBarTokens``
- ``RequestRowTokens``
- ``ProfileTileTokens``
- ``FilterSheetTokens``
- ``CallControlsTokens``
- ``ParticipantGridTokens``
- ``ProfileCardTokens``
- ``RecordingBarTokens``
- ``MediaViewerTokens``
- ``PreferenceFormTokens``
- ``ComposerTokens``
- ``FileCardTokens``
- ``MediaMosaicTokens``
- ``PollCardTokens``
- ``LocationCardTokens``
- ``AnswerCardTokens``
- ``SwiftUI/View/componentTokens(_:_:)``
- ``MediaGridTokens``
- ``PhotoSlotGridTokens``
- ``PromotionListTokens``
- ``SlotPickerTokens``
- ``QuestionAnswerRowTokens``
- ``InstallmentPlanPickerTokens``
- ``CategoryTileTokens``
- ``ThumbnailStripTokens``
- ``CollectionCardTokens``
- ``BadgeTokens``
- ``CompletionListTokens``
- ``ShelfTokens``
- ``RailSplitTokens``
- ``ScanOverlayTokens``
- ``CelebrationOverlayTokens``
- ``WatermarkTokens``
- ``StepMarkerTokens``
- ``FilledTrackTokens``
- ``BundlePickerTokens``

### Atoms: colour and contrast

- ``SRGBColor``
- ``ContrastRequirement``
- ``ContrastFailure``

### Atoms: tokens

- ``Spacing``
- ``Motion``
- ``HitArea``
- ``TextRole``

### Atoms: styles, behaviours and layout

- ``SwiftUI/View/textRole(_:)``
- ``SwiftUI/View/textTone(_:)``
- ``SwiftUI/View/textStyle(_:)``
- ``SwiftUI/View/motion(_:value:)``
- ``SwiftUI/View/motionTransition(_:)``
- ``SwiftUI/View/autoplaysWhenVisible(_:)``
- ``SwiftUI/View/minimumHitArea(_:)``
- ``TextButtonStyle``
- ``CaptionLabelStyle``
- ``SwiftUI/View/skeleton(_:)``
- ``SwiftUI/View/disabledReason(_:)``
- ``SwiftUI/View/haptic(_:trigger:)``
- ``SwiftUI/View/holdAction(duration:progress:label:perform:)-(_,_,Text,_)``
- ``SwiftUI/View/snapsToCorners(allowed:corner:)``
- ``SwiftUI/View/snapsToCorners(free:)``
- ``ScreenCorner``
- ``FlowStack``
- ``SwiftUI/View/log(_:)``

### Atoms: surfaces and overlays

- ``SurfaceRole``
- ``GlassSurface``
- ``SwiftUI/View/surface(_:isSelected:isFocused:isInvalid:isInteractive:)``
- ``SwiftUI/View/surface(_:in:isSelected:isFocused:isInvalid:isInteractive:)``
- ``CardSurfaceButtonStyle``
- ``SwiftUI/View/legibilityScrim(edge:)``

### Atoms: symbols, marks and placeholders

- ``Icon``
- ``Separator``
- ``RatingSymbol``
- ``IndicatorDot``
- ``SelectionMark``
- ``StepConnector``
- ``ViewfinderFrame``
- ``SkeletonBlock``

### Atoms: text and counts

- ``CountText``
- ``TimestampText``
- ``ArrivalText``
- ``ArrivalFormatStyle``
- ``StockStatusText``
- ``MatchHighlightText``

### Atoms: controls and gestures

- ``SymbolToggleStyle``
- ``SwiftUI/View/edgeSwipeAction(edge:systemImage:label:threshold:perform:)-(_,_,Text,_,_)``
- ``SwiftUI/View/selectableRow(isSelecting:isSelected:)``
- ``ActionSource``

### Atoms: conversation shapes, marks and text

- ``BubbleShape``
- ``DeliveryMark``
- ``DurationText``
- ``DistanceText``

### Molecules: buttons and fields

- ``PrimaryButtonStyle``
- ``SecondaryButtonStyle``
- ``FloatingButtonStyle``
- ``SwiftUI/View/buttonLoading(_:)``
- ``IconButton``
- ``SwiftUI/View/fieldSurface(isFocused:isInvalid:)``

### Molecules: people, labels and symbols

- ``Avatar``
- ``Badge``
- ``BadgeTransition``
- ``SwiftUI/View/badgeTransition(_:)``
- ``Chip``
- ``ChipToggleStyle``
- ``IconTile``

### Molecules: prices, ratings and counts

- ``PriceText``
- ``OriginalPriceText``
- ``CountdownText``
- ``RatingIndicator``
- ``RatingIndicatorStyle``
- ``SwiftUI/View/ratingIndicatorStyle(_:)``

### Molecules: marks, placeholders and covers

- ``VerificationBadge``
- ``StepMarker``
- ``SwipeStamp``
- ``ImagePlaceholder``
- ``SwiftUI/View/concealed(_:label:)``

### Molecules: controls, gauges and rings

- ``SelectionMarkToggleStyle``
- ``Swatch``
- ``CapacityGaugeStyle``
- ``RingGaugeStyle``
- ``RingGaugeStyle/Reading``
- ``RingProgressViewStyle``
- ``SegmentedRing``

### Molecules: rows, banners and content

- ``ListRow``
- ``Banner``
- ``BannerAnnouncement``
- ``SwiftUI/View/bannerAnnounces(_:)``
- ``BannerStyle``
- ``SwiftUI/View/bannerStyle(_:)``
- ``TipCardStyle``
- ``RatingPicker``
- ``PageIndicator``
- ``SectionHeader``
- ``ExpandableText``
- ``LocationLine``
- ``DisclosureRow``
- ``DisclosureRowStyle``

### Molecules: choosing, adjusting and confirming

- ``QuantityStepper``
- ``RangeSlider``
- ``SortMenu``
- ``HoldToConfirmButton``

### Molecules: forms, notes and links

- ``PhoneField``
- ``CooldownButton``
- ``Footnote``
- ``SponsoredMark``
- ``LinkConfirmation``
- ``SwiftUI/View/confirmsOpeningLinks(_:)``

### Molecules: entry and feedback

- ``SearchField``
- ``SearchField/Accessory``
- ``SearchSuggestionRow``
- ``CopyableText``
- ``Toast``
- ``SwiftUI/View/toast(item:edge:duration:content:)``

### Molecules: conversation

- ``TimestampLine``
- ``InlineNotice``
- ``SendButton``
- ``WaveformBars``
- ``TypingDots``
- ``CodeGroupsText``
- ``SwiftUI/View/watermark(_:)``

### Molecules: measures and the camera

- ``ScaleIndicator``
- ``ShutterButton``

### Organisms: content, progress and empty states

- ``EmptyState``
- ``TagList``
- ``FactRow``
- ``FactList``
- ``Countdown``
- ``StepProgress``
- ``StatusTimeline``
- ``ShipmentTimeline``
- ``OngoingBar``

### Organisms: prices, choosing and actions

- ``PriceLabel``
- ``PriceLabel/SecondPrice``
- ``PriceTone``
- ``SwiftUI/View/priceTone(_:)``
- ``PriceBreakdown``
- ``RatingBreakdown``
- ``ChipGroup``
- ``ChoiceGroup``
- ``OptionSearchList``
- ``PeoplePicker``
- ``PeoplePicker/Person``
- ``NotificationRow``
- ``PaymentMethodRow``
- ``SwatchPicker``
- ``SwatchPicker/Option``
- ``SwatchStyle``
- ``SwiftUI/View/swatchStyle(_:)``
- ``FilterToken``
- ``FilterBar``
- ``FacetSection``
- ``FilterSheet``
- ``FilterSheetStyle``
- ``SwiftUI/View/filterSheetStyle(_:)``
- ``PreferenceForm``
- ``LoadedImage``
- ``ActionBar``
- ``BarAction``
- ``BidPanel``
- ``BidPanel/Words``
- ``BidHistoryList``
- ``BidHistoryList/Bid``

### Organisms: forms, features and held-back content

- ``FormField``
- ``CheckedField``
- ``FeatureRow``
- ``PermissionPrompt``
- ``ReportForm``
- ``ReportForm/Reason``
- ``AddressForm``
- ``PostalAddress/Part``
- ``AddressFormField``
- ``ReviewComposer``
- ``ReviewDraft/Part``
- ``ReviewComposerField``
- ``ReviewDraft``
- ``GatedContent``

### Organisms: entry, feedback and people

- ``HistogramRow``
- ``SwipeActionBar``
- ``CardStack``
- ``CardStackState``
- ``CardSwipe``
- ``SwipeDirection``
- ``CodeField``
- ``AddressCard``
- ``ProviderCard``
- ``SearchSuggestionRow/photo(_:)``
- ``Avatar/photo(_:)``
- ``Avatar/presence(_:)``
- ``Avatar/editable(action:)``
- ``AvatarRing``
- ``Avatar/ring(_:)``
- ``DecoratedAvatar``
- ``AvatarStack``

### Organisms: codes, choices and allowances

- ``CouponField``
- ``NumberPad``
- ``PollOptionRow``
- ``SuggestionChips``
- ``TabStrip``
- ``QuotaMeter``

### Organisms: conversation

- ``ReceiptRow``
- ``TypingIndicator``
- ``ReactionStrip``
- ``ReactionPicker``
- ``VoiceClipPlayer``
- ``TransferOverlay``
- ``JumpButton``
- ``QuoteBlock``
- ``LinkCard``
- ``ThreadRow``
- ``QuoteBar``
- ``PersonTitle``
- ``RecordingBar``
- ``Composer``
- ``Bubble``
- ``BubbleSender``
- ``BubbleForwarding``
- ``BubbleStyle``
- ``FileCard``
- ``PollCard``
- ``LocationCard``

### Organisms: media

- ``Carousel``
- ``MediaThumbnail``
- ``MediaControls``
- ``ZoomableImage``
- ``SwiftUI/View/onZoomChange(_:)``
- ``ProductGallery``
- ``Turntable``
- ``MediaViewer``
- ``MediaViewerAction``
- ``MediaMosaic``
- ``MediaGrid``
- ``ThumbnailStrip``
- ``CaptureControls``
- ``StoryViewer``
- ``ScanOverlay``

### Organisms: calls

- ``ActionTile``
- ``CallHeader``
- ``CallRow``
- ``ParticipantTile``
- ``ParticipantVideo``
- ``CallControls``
- ``ParticipantGrid``

### Organisms: measures and tables

- ``ThresholdNote``
- ``CompletenessCard``
- ``DataTable``
- ``ComparisonTable``
- ``ComparisonTable/Item``
- ``ComparisonTable/Attribute``

### Organisms: places, contacts, codes and settings

- ``PlaceRow``
- ``SharedContactCard``
- ``QRCodeImage``
- ``SwiftUI/View/qrCodeCopyable(_:)``
- ``SecurityCodeCard``
- ``ThemePicker``

### Organisms: products, carts, delivery and reviews

- ``ProductCard``
- ``ProductCardStyle``
- ``SwiftUI/View/productCardStyle(_:)``
- ``CartRow``
- ``PromotionTile``
- ``VariantPicker``
- ``BundlePicker``
- ``DeliveryCheck``
- ``DeliveryPromiseLine``
- ``ReviewRow``
- ``PromotionList``
- ``SlotPicker``
- ``QuestionAnswerRow``
- ``InstallmentPlanPicker``
- ``StoredBalanceRow``
- ``ListingRow``
- ``LocationPicker``
- ``CategoryTile``
- ``CollectionCard``
- ``ProductDeclarations``
- ``ProductDeclarations/Declaration``
- ``DealCard``
- ``DealCard/Opening``
- ``DealCard/Claim``
- ``OrderRow``

### Organisms: profiles and requests

- ``RequestActionBar``
- ``RequestRow``
- ``ProfileTile``
- ``ProfileCard``
- ``SafetyMenu``
- ``ProfilePhotoGallery``
- ``ProfileSection``
- ``VerificationList``
- ``MatchBreakdown``
- ``AnswerCard``
- ``GeneratedAnswerCard``
- ``CelebrationOverlay``
- ``PhotoSlotGrid``

### Organisms: finding

- ``FindBar``
- ``SwiftUI/View/completionList(isPresented:items:edge:onChoose:row:)``
- ``RailSplit``
- ``Shelf``
- ``VoiceSearchOverlay``

### Templates: lists and grids

- ``ListTemplate``
- ``GridTemplate``
- ``SwiftUI/View/gridFullWidth(_:)``
- ``SearchTemplate``
- ``CategoryBrowserTemplate``

### Templates: details and flows

- ``DetailTemplate``
- ``InfoTemplate``
- ``StepFlowTemplate``
- ``StepFlowProxy``
- ``OutcomeTemplate``
- ``SignInTemplate``
- ``SignInProxy``
- ``OnboardingTemplate``
- ``OnboardingProxy``

### Templates: settings and forms

- ``SettingsTemplate``
- ``SwiftUI/View/collapsibleSection(isExpanded:)``
- ``FormTemplate``
- ``FormProxy``
- ``FormProblem``
- ``SwiftUI/View/formField(_:focus:)``

### Templates: conversation

- ``ConversationTemplate``
- ``ConversationProxy``
- ``ConversationScrollToNewest``

### Templates: security and sharing

- ``LockTemplate``
- ``LockProxy``
- ``ShareCodeTemplate``

### Templates: places

- ``PlacePickerTemplate``
- ``PlacePickerProxy``
- ``PlacePickerList``

### Templates: calls

- ``CallTemplate``

### Templates: media

- ``DiscoveryTemplate``
- ``MediaSendTemplate``
- ``MediaSendProxy``
- ``PagedFeedTemplate``
- ``CameraTemplate``
- ``CameraMode``
- ``LiveStreamTemplate``
- ``LiveStreamProxy``
- ``StreamPhase``

### Templates: tabs, and chrome that follows the scroll

- ``TabbedTemplate``
- ``SwiftUI/View/foldsOnScroll()``
- ``SwiftUI/View/revealsBarOnceScrolledPast()``

### Templates: activities

- ``LiveProgressTemplate``
- ``LiveProgressLayout``

### Templates: sheets

- ``SheetTemplate``
- ``SheetDetent``
