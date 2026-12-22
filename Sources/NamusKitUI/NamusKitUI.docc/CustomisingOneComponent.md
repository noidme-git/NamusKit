# Customising one component

Change how one kind of component looks, for the whole app or one part of it, without writing a theme of your own.

## Overview

A ``Theme`` decides the look of every component, and most changes belong there: a brand's colours, its corners, its
density. Sometimes one kind of component needs its own look, such as tighter chips in an app's product filters, or
larger icon buttons in its editor's toolbar. For that, each component with tokens has a tokens type, whose values are
all optional:

| Component | Tokens | What they change |
|---|---|---|
| ``Chip``, ``ChipToggleStyle`` | ``ChipTokens`` | Padding, spacing, the title's weight and size, shape, material, edge, selected tone |
| ``IconButton`` | ``IconButtonTokens`` | Width at each control size, the symbol's share and weight, shape |
| ``BubbleShape``, ``Bubble`` | ``BubbleTokens`` | Whether a run's first bubble has a tail; a bubble's padding and spacing |
| ``HistogramRow`` | ``HistogramRowTokens`` | The bar's tone, the selected surface's tone, padding |
| ``SwipeActionBar`` | ``SwipeActionBarTokens`` | Spacing, the buttons' control sizes |
| ``SearchField`` | ``SearchFieldTokens`` | The search and clear symbols |
| ``SearchSuggestionRow`` | ``SearchSuggestionRowTokens`` | Each kind's symbol, the fill symbol, spacing |
| ``Toast`` | ``ToastTokens`` | Padding, the margin from the edge, the action's tone |
| ``CodeField`` | ``CodeFieldTokens`` | The space between the boxes |
| ``CopyableText`` | ``CopyableTextTokens`` | The text style, the copy and copied symbols, the copied tone |
| ``AddressCard`` | ``AddressCardTokens`` | Padding, spacing, the menu's inset and the badges' tone |
| `presence(_:)` on ``Avatar`` | ``AvatarPresenceTokens`` | The dot's tone, the surface of the cut-out around it |
| `editable(action:)` on ``Avatar`` | ``AvatarEditableTokens`` | The edit button's symbol and tone |
| `ring(_:)` on ``Avatar`` | ``AvatarRingTokens`` | The gap between the ring and the picture |
| ``AvatarStack`` | ``AvatarStackTokens`` | How far the faces overlap, the cut-out's surface, the count's tone |
| ``CouponField`` | ``CouponFieldTokens`` | Spacing, the button's control size, the applied and refused symbols |
| ``PollOptionRow`` | ``PollOptionRowTokens`` | The bar's tone, the chosen option's tone, spacing |
| ``ReceiptRow`` | ``ReceiptRowTokens`` | The label's text role, the member's face size, spacing |
| ``HoldToConfirmButton`` | ``HoldToConfirmButtonTokens`` | The control size, the symbol in the ring, spacing |
| ``CooldownButton`` | ``CooldownButtonTokens`` | The title's tone, the space between the title and the time left |
| ``ExpandableText`` | ``ExpandableTextTokens`` | The words' text role, the tone of the button that shows more or less |
| ``Footnote`` | ``FootnoteTokens`` | The line's text role, the space before its button and inside its sheet |
| ``InlineNotice`` | ``InlineNoticeTokens`` | Padding, the words' text role |
| ``PageIndicator`` | ``PageIndicatorTokens`` | Spacing, the dots' size, the current page's tone, how many dots show at most |
| ``PhoneField`` | ``PhoneFieldTokens`` | The calling code's tone, the space between the code and the number |
| ``QuantityStepper`` | ``QuantityStepperTokens`` | The buttons' control size, the number's text role, spacing |
| ``RangeSlider`` | ``RangeSliderTokens`` | The filled track's tone, whether the values show, the space between the values and the track, how much a thumb grows while dragged |
| ``RatingIndicator`` | ``RatingIndicatorTokens`` | The symbol and its tone, spacing |
| ``RatingPicker`` | ``RatingPickerTokens`` | Spacing, the symbols' size, the chosen symbols' tone |
| ``ScaleIndicator`` | ``ScaleIndicatorTokens`` | The marker's tone and size, the words' text role, the space between the line and the words |
| ``SectionHeader`` | ``SectionHeaderTokens`` | The title's text role, the action's tone, spacing |
| ``SendButton`` | ``SendButtonTokens`` | The tone, the control size, how long Send is held to send later, the shortest recording kept |
| ``ShutterButton`` | ``ShutterButtonTokens`` | The control size, how long a press lasts before it records, the recording tone |
| ``SortMenu`` | ``SortMenuTokens`` | The symbol, the words' text role |
| ``SponsoredMark`` | ``SponsoredMarkTokens`` | The tone of the mark and its button, the space between them |
| ``TimestampLine`` | ``TimestampLineTokens`` | Spacing, the words' text role |
| ``NumberPad`` | ``NumberPadTokens`` | The keys' control size, spacing, the keys' letters, how far the dots shake |
| ``SuggestionChips`` | ``SuggestionChipsTokens`` | The symbol before each suggestion, spacing |
| ``QuotaMeter`` | ``QuotaMeterTokens`` | The bar's tone, and its tone once none are left |
| `watermark(_:)` | ``WatermarkTokens`` | How opaque the mark is, how far its edge blurs, the same at every density |
| ``StepMarker`` | ``StepMarkerTokens`` | The diameter, the same at every density |
| ``RangeSlider``, ``ScaleIndicator``, ``CapacityGaugeStyle``, ``PageIndicator`` | ``FilledTrackTokens`` | The track's thickness, the same at every density |
| ``TagList`` | ``TagListTokens`` | The tone of a highlighted tag and the symbol it leads with |
| ``Countdown`` | ``CountdownTokens`` | The symbol before the time, the space between them |
| ``StepProgress`` | ``StepProgressTokens`` | The step titles' text role, the space between a marker and its title |
| ``StatusTimeline`` | ``StatusTimelineTokens`` | The step titles' text role, the space between steps, how each step's date is written |
| ``FactRow`` | ``FactRowTokens`` | The label's, the value's and an emphasised row's text roles, the space between the label and the value |
| ``PriceLabel`` | ``PriceLabelTokens`` | Spacing, the discount's tone, the caption's text role |
| ``ChipGroup`` | ``ChipGroupTokens`` | The space between chips and under the title, the space between wrapped lines |
| ``FilterToken`` | ``FilterTokenTokens`` | The chip's tone, the remove button's symbol |
| ``LoadedImage`` | ``LoadedImageTokens`` | Whether it's clipped to the card's shape; how far a preview blurs, the same at every density |
| ``EmptyState`` | ``EmptyStateTokens`` | The symbol of a failure that names none, the retry button's control size |
| ``ActionBar`` | ``ActionBarTokens`` | Padding, the space between the summary and the actions |
| ``FormField``, ``LabelledInput`` | ``FormFieldTokens`` | The text roles of the label, the help and the symbol or unit beside typed digits, spacing |
| ``FeatureRow`` | ``FeatureRowTokens`` | The icon's shape and the text style it's sized by, the title's and the detail's text roles, spacing |
| ``GatedContent`` | ``GatedContentTokens`` | The message's text role, padding, spacing |
| ``TypingIndicator`` | ``TypingIndicatorTokens`` | The avatar's size in a group, the padding inside the bubble |
| ``ReactionStrip`` | ``ReactionStripTokens`` | How many reactions show before the rest are counted, spacing, the tone of the person's own |
| ``ReactionPicker`` | ``ReactionPickerTokens`` | The text style the choices are sized to, spacing |
| ``VoiceClipPlayer`` | ``VoiceClipPlayerTokens`` | The speaker's avatar size, spacing, the speeds it steps through, how far a swipe or an arrow key moves it |
| ``TransferOverlay`` | ``TransferOverlayTokens`` | The ring's tone, the control size of the button and its ring |
| ``ActionTile`` | ``ActionTileTokens`` | The symbol's diameter, the tone of a tile that's on, the space between the symbol and its word |
| ``CallHeader`` | ``CallHeaderTokens`` | The avatar's size, the name's text role, spacing |
| ``CallRow`` | ``CallRowTokens`` | The avatar's size, a missed call's tone, spacing |
| ``JumpButton`` | ``JumpButtonTokens`` | The tone of the new items' count, the control size |
| ``ThresholdNote`` | ``ThresholdNoteTokens`` | The bar's tone before the threshold, and its tone once reached |
| ``CompletenessCard`` | ``CompletenessCardTokens`` | The ring's tone while there's more to do and once complete, its control size, spacing |
| ``PlaceRow`` | ``PlaceRowTokens`` | The icon's shape and tone, spacing |
| ``SharedContactCard`` | ``SharedContactCardTokens`` | The avatar's size, spacing |
| ``ThemePicker`` | ``ThemePickerTokens`` | The space between samples, the padding inside each |
| ``DataTable`` | ``DataTableTokens`` | The tone of a highlighted row or column, the cells' text role, the padding inside a cell |
| ``SecurityCodeCard`` | ``SecurityCodeCardTokens`` | How many characters each group of the code holds, spacing |
| ``ChoiceGroup`` | ``ChoiceGroupTokens`` | Spacing, the padding around each row |
| ``PaymentMethodRow`` | ``PaymentMethodRowTokens`` | The logo's side, the badge's tone |
| ``FactList`` | ``FactListTokens`` | Padding, the space between rows |
| ``PriceBreakdown`` | ``PriceBreakdownTokens`` | Padding, the space between rows, the savings' tone |
| ``RatingBreakdown`` | ``RatingBreakdownTokens`` | Padding, spacing |
| ``SwatchPicker`` | ``SwatchPickerTokens`` | Spacing |
| ``FilterBar`` | ``FilterBarTokens`` | Spacing, padding |
| ``Carousel`` | ``CarouselTokens`` | The space between the pages and the indicator |
| ``QuoteBlock`` | ``QuoteBlockTokens`` | The bar's width, spacing, the thumbnail's side |
| ``LinkCard`` | ``LinkCardTokens`` | Padding, spacing, a full card's picture shape, a compact card's thumbnail side |
| ``MediaThumbnail`` | ``MediaThumbnailTokens`` | The space between the picture's edges and the marks on it |
| ``MediaControls`` | ``MediaControlsTokens`` | Spacing, how far a swipe or an arrow key moves the position |
| ``ZoomableImage`` | ``ZoomableImageTokens`` | How far a picture magnifies at most |
| ``OptionSearchList`` | ``OptionSearchListTokens`` | Spacing, the padding around each row |
| ``NotificationRow`` | ``NotificationRowTokens`` | Spacing, the thumbnail's side |
| ``PeoplePicker`` | ``PeoplePickerTokens`` | Spacing, the padding around each row |
| ``ThreadRow`` | ``ThreadRowTokens`` | Spacing, the picture's size |
| ``ShipmentTimeline`` | ``ShipmentTimelineTokens`` | Padding, spacing, the side of each item's photo |
| ``ProductCard`` | ``ProductCardTokens`` | Spacing, padding, the photo's shape, a list card's photo side, how many colours show, the saved tone |
| ``CartRow`` | ``CartRowTokens`` | The photo's side, the space between lines, padding |
| ``VariantPicker`` | ``VariantPickerTokens`` | The space between one dimension and the next |
| ``DeliveryCheck`` | ``DeliveryCheckTokens`` | The space between the field, its button and the estimate |
| ``ProductGallery`` | ``ProductGalleryTokens`` | The space between the pages and the strip, the strip's picture side and spacing |
| ``ReviewRow`` | ``ReviewRowTokens`` | Spacing, the photos' side and spacing |
| ``FacetSection`` | ``FacetSectionTokens`` | The space between the heading and its control |
| ``CardStack`` | ``CardStackTokens`` | How far in from the card's edges a stamp shows |
| ``QuoteBar`` | ``QuoteBarTokens`` | Padding |
| ``OngoingBar`` | ``OngoingBarTokens`` | The space around and between its parts |
| ``PersonTitle`` | ``PersonTitleTokens`` | The avatar's size, spacing |
| ``ParticipantTile`` | ``ParticipantTileTokens`` | The inset of the name and marks, the avatar's size while video is off |
| ``RequestActionBar`` | ``RequestActionBarTokens`` | The space between the summary's parts |
| ``RequestRow`` | ``RequestRowTokens`` | Spacing, the picture's size |
| ``ProfileTile`` | ``ProfileTileTokens`` | Padding, spacing, the photo's shape |
| ``FilterSheet`` | ``FilterSheetTokens`` | Padding, the space between facets |
| ``CallControls`` | ``CallControlsTokens`` | The space between tiles, the tones of the answer and end actions |
| ``ParticipantGrid`` | ``ParticipantGridTokens`` | Spacing, the width of your own tile, the strip's height, a tile's shortest side |
| ``ProfileCard`` | ``ProfileCardTokens`` | Padding, spacing, the least share of its height the photos keep |
| ``RecordingBar`` | ``RecordingBarTokens`` | Padding, spacing |
| ``MediaViewer`` | ``MediaViewerTokens`` | The padding inside its bars, spacing |
| ``PreferenceForm`` | ``PreferenceFormTokens`` | Padding, the space between facets |
| ``Composer`` | ``ComposerTokens`` | Padding, spacing, how many lines the field grows to |
| ``FileCard`` | ``FileCardTokens`` | Spacing |
| ``MediaMosaic`` | ``MediaMosaicTokens`` | The space between an album's tiles |
| ``PollCard`` | ``PollCardTokens`` | Spacing |
| ``LocationCard`` | ``LocationCardTokens`` | Spacing |
| ``AnswerCard`` | ``AnswerCardTokens`` | The heart's tone while the answer is liked |
| ``MediaGrid`` | ``MediaGridTokens`` | A tile's least side, the space between tiles |
| ``PhotoSlotGrid`` | ``PhotoSlotGridTokens`` | How many slots sit side by side, a slot's shape, spacing |
| ``PromotionList`` | ``PromotionListTokens`` | Padding, the space between offers |
| ``SlotPicker`` | ``SlotPickerTokens`` | The space between the days and the day's windows |
| ``QuestionAnswerRow`` | ``QuestionAnswerRowTokens`` | The space between the row's parts |
| ``InstallmentPlanPicker`` | ``InstallmentPlanPickerTokens`` | The space between the lines of a plan's row |
| ``CategoryTile`` | ``CategoryTileTokens`` | Padding, spacing, the picture's shape |
| ``ThumbnailStrip`` | ``ThumbnailStripTokens`` | Each picture's side, spacing |
| ``CollectionCard`` | ``CollectionCardTokens`` | Padding, the space between its covers |
| `completionList(isPresented:items:edge:onChoose:row:)` | ``CompletionListTokens`` | How far the list reaches before its rows scroll, the same at every density |
| ``ScanOverlay`` | ``ScanOverlayTokens`` | The aim frame's side, as a share of the overlay's shorter side |
| ``CelebrationOverlay`` | ``CelebrationOverlayTokens`` | The sparkle's size as it shows and once it has burst, as scales of what it's behind |
| ``BundlePicker`` | ``BundlePickerTokens`` | Each photo's side, the space between a photo and its plus mark |
| ``RailSplit`` | ``RailSplitTokens`` | The rail's share of the split's width |
| ``Shelf`` | ``ShelfTokens`` | How much of the next card shows, as a share of a card's width |
| ``Badge`` | ``BadgeTokens`` | Its least side, and how much a count badge grows for a moment as its count changes |

A value you leave out keeps the theme's, worked out where the component is drawn. Lengths are in points at the
regular density, as the theme's own sizes are, so the theme's ``Theme/Density`` still scales them, unless its row says
it's the same at every density, and components that grow with Dynamic Type still do.

### For the whole app

Put the overrides in the theme's ``Theme/Components``:

```swift
var components = Theme.Components()
components.chip = ChipTokens(shape: .roundedRectangle, selectedTone: .success)
components.bubble = BubbleTokens(drawsTail: false)

let theme = Theme(brand: brand, components: components)
```

### For one part of the app

Apply `componentTokens(_:_:)` to the part that differs. Here it's two of the app's own views, `ProductFilters` and
`EditorToolbar`, and the app names the product filters' chip tokens once, so its tests check the values they're drawn
with:

```swift
extension ChipTokens {
    static let productFilters = ChipTokens(padding: Theme.ControlPadding(vertical: 4, horizontal: 10))
}

ProductFilters()
    .componentTokens(\.chip, .productFilters)

EditorToolbar()
    .componentTokens(\.iconButton, IconButtonTokens(diameters: [.regular: 40]))
```

### How the layers combine

A component's look comes from three layers, value by value, each over the one before:

1. The standard tokens, from the theme as it applies where the component is drawn: its sizes, corners, type and
   surfaces, with the accessibility settings there.
2. The theme's ``Theme/Components``.
3. The overrides of the part of the app it's drawn in, the nearest last.

So the product filters' padding override keeps the theme's chip shape, and a screen that overrides the selected tone
inside them keeps their padding.

### What no override changes

The kit applies its accessibility rules after the last layer, in one place, so an override can't break them:

- Taps count over at least ``HitArea/minimumSize``, however small a control is drawn.
- Anything people act on keeps the theme's edge for it, at least thin with Increase Contrast.
- Any material turns solid with Reduce Transparency.
- Motion goes through the theme's ``Theme/MotionStyle``, so Reduce Motion still wins.
- Lengths never go below zero, and shares stay between 0 and 1. Sizes the density puts on the 2-point grid, such as
  an icon button's width, are at least 2 points.

Colours are never given as colours: a component's tokens pick a ``Tone``, and its surface a material, so the palette's
contrast rules still hold. Check a theme with overrides in your tests, as you would any theme of your own:

```swift
@Test func themeReads() {
    #expect(theme.verify().isEmpty)
}

@Test func productFiltersRead() {
    // The same tokens ProductFilters passes to componentTokens(\.chip, _:).
    #expect(theme.verify(overrides: Theme.Components(chip: .productFilters)).isEmpty)
}
```

``Theme/verify(overrides:)`` measures every surface role and the theme's own ``Theme/Components`` in every
appearance, and says which part of the theme fails and how. The overrides a part of the app passes to
`componentTokens(_:_:)` aren't part of the theme, so check them the same way: pass them as `overrides`, which checks
the theme as it's drawn in that part of the app, with those tokens over its own, nearest last as there.

### Logging

`componentTokens(_:_:)` writes to the log under "ui.theme", at notice, which component a part of the app overrides,
when its views appear and when that changes. It never writes the values, which are your app's look.
