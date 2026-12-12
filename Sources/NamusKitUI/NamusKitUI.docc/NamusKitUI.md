# ``NamusKitUI``

A design system for SwiftUI apps: switchable themes made from a brand, surfaces by role, and accessible components.

## Overview

An app describes itself in a ``Brand``: an accent colour, its status colours, neutral or tinted surfaces, and its
type. A ``Theme`` works out the rest: a palette for light and dark, at standard and increased contrast, in which every
text colour reads on every surface at WCAG AA (AAA with Increase Contrast). A colour that already reads is kept
exactly; any other keeps its hue and moves only its lightness. An app with a designer's own colours makes its theme
from palettes drawn by hand instead, with
``Theme/init(typography:surfaces:corners:borders:elevation:density:sizes:opacities:motion:haptics:components:palette:)``,
and checks the theme with ``Theme/verify(overrides:)``.

A theme decides every other visual choice too: what each kind of surface is drawn with (Liquid Glass, an opaque
surface at a height, a system material, or only an edge), corners, borders, elevation, density, the sizes and
opacities controls share, motion, haptics, and how each kind of component differs from the standard look.
Six families ship, each made from a brand: ``Theme/glass``, the default, ``Theme/solid``, ``Theme/elevated``,
``Theme/outlined``, ``Theme/immersive`` and ``Theme/highContrast``. Views ask for a ``SurfaceRole`` with
`surface(_:isSelected:isFocused:isInvalid:isInteractive:)`, never for a material, so every view follows the theme.
See <doc:Themes>.

The components read the theme from the environment, follow Dynamic Type through the system's text styles, name
themselves to VoiceOver and Voice Control, take taps over Apple's minimum area, and lay out from the leading edge, so
they mirror in right-to-left languages. Each says in its documentation what VoiceOver reads of it. The theme applies
the accessibility settings once for all of them: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate
Without Color and Dynamic Type.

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
banner's close button, "Dismiss". The molecules add theirs: a price that's "Unavailable", "Rated 4.3 out of 5" and
"1,204 ratings", "No ratings yet", a stepper's "Quantity", "Decrease quantity", "Increase quantity" and "Remove", a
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

The kit's parts are grouped by level, as its folders are: atoms are the smallest views, styles and modifiers, and the
values under them (the theme, tokens, colour and surfaces); molecules are made of atoms. Each part's documentation
ends with what it's made of and what uses it.

### Essentials

- <doc:Themes>
- <doc:CustomisingOneComponent>
- <doc:Logging>
- <doc:Values>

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
- ``SwiftUI/View/componentTokens(_:_:)``

### Atoms: colour and contrast

- ``SRGBColor``
- ``ContrastRequirement``
- ``ContrastFailure``

### Atoms: tokens

- ``Spacing``
- ``Motion``
- ``HitArea``

### Atoms: styling modifiers

- ``SurfaceRole``
- ``GlassSurface``
- ``SwiftUI/View/surface(_:isSelected:isFocused:isInvalid:isInteractive:)``
- ``SwiftUI/View/surface(_:in:isSelected:isFocused:isInvalid:isInteractive:)``
- ``TextRole``
- ``SwiftUI/View/textRole(_:)``
- ``SwiftUI/View/textStyle(_:)``
- ``SwiftUI/View/motion(_:value:)``
- ``SwiftUI/View/motionTransition(_:)``
- ``SwiftUI/View/haptic(_:trigger:)``
- ``SwiftUI/View/minimumHitArea(_:)``
- ``SwiftUI/View/log(_:)``

### Atoms: buttons and fields

- ``PrimaryButtonStyle``
- ``SecondaryButtonStyle``
- ``FloatingButtonStyle``
- ``TextButtonStyle``
- ``CardSurfaceButtonStyle``
- ``IconButton``
- ``SwiftUI/View/fieldSurface(isFocused:isInvalid:)``

### Atoms: people, labels and symbols

- ``Avatar``
- ``Badge``
- ``Chip``
- ``ChipToggleStyle``
- ``Icon``
- ``Separator``

### Atoms: text, prices and counts

- ``PriceText``
- ``OriginalPriceText``
- ``CountText``
- ``CountdownText``
- ``TimestampText``
- ``StockStatusText``
- ``MatchHighlightText``

### Atoms: marks

- ``RatingSymbol``
- ``IndicatorDot``
- ``SelectionMark``
- ``VerificationBadge``
- ``StepMarker``
- ``StepConnector``
- ``SwipeStamp``

### Atoms: placeholders

- ``ImagePlaceholder``
- ``SkeletonBlock``
- ``SwiftUI/View/skeleton(_:)``

### Atoms: controls and gauges

- ``SymbolToggleStyle``
- ``SelectionMarkToggleStyle``
- ``Swatch``
- ``CapacityGaugeStyle``
- ``RingGaugeStyle``

### Atoms: rings

- ``RingProgressViewStyle``
- ``SegmentedRing``

### Atoms: gestures

- ``SwiftUI/View/edgeSwipeAction(edge:systemImage:label:threshold:perform:)-(_,_,Text,_,_)``
- ``SwiftUI/View/selectableRow(isSelecting:isSelected:)``
- ``SwiftUI/View/snapsToCorners(allowed:corner:)``
- ``ScreenCorner``
- ``SwiftUI/View/holdAction(duration:progress:label:perform:)-(_,_,Text,_)``
- ``ActionSource``

### Atoms: layout and overlays

- ``FlowStack``
- ``SwiftUI/View/legibilityScrim(edge:)``
- ``SwiftUI/View/concealed(_:label:)``

### Atoms: conversation shapes, marks and text

- ``BubbleShape``
- ``DeliveryMark``
- ``DurationText``
- ``WaveformBars``
- ``TypingDots``
- ``CaptionLabelStyle``
- ``DistanceText``
- ``CodeGroupsText``
- ``SwiftUI/View/watermark(_:)``

### Molecules

- ``IconTile``
- ``ListRow``
- ``Banner``
- ``BannerAnnouncement``
- ``SwiftUI/View/bannerAnnounces(_:)``
- ``BannerStyle``
- ``SwiftUI/View/bannerStyle(_:)``
- ``EmptyState``
- ``QRCodeImage``
- ``SwiftUI/View/qrCodeCopyable(_:)``
- ``RatingPicker``
- ``PageIndicator``
- ``TagList``
- ``Countdown``
- ``StepProgress``
- ``StatusTimeline``
- ``SectionHeader``
- ``ExpandableText``
- ``FactRow``

### Molecules: prices and ratings

- ``PriceLabel``
- ``RatingIndicator``

### Molecules: choosing and adjusting

- ``QuantityStepper``
- ``RangeSlider``
- ``ChipGroup``
- ``FilterToken``
- ``SortMenu``

### Molecules: images, failures and actions

- ``LoadedImage``
- ``ActionBar``
- ``BarAction``

### Molecules: forms

- ``PhoneField``
- ``FormField``
- ``CooldownButton``

### Molecules: notes, features and held-back content

- ``Footnote``
- ``FeatureRow``
- ``GatedContent``
- ``SponsoredMark``
- ``LinkConfirmation``
- ``SwiftUI/View/confirmsOpeningLinks(_:)``

### Molecules: entry, feedback and people

- ``HistogramRow``
- ``SwipeActionBar``
- ``SearchField``
- ``SearchSuggestionRow``
- ``Toast``
- ``SwiftUI/View/toast(item:edge:duration:content:)``
- ``CodeField``
- ``CopyableText``
- ``AddressCard``
- ``Avatar/presence(_:)``
- ``Avatar/editable(action:)``
- ``AvatarRing``
- ``Avatar/ring(_:)``
- ``DecoratedAvatar``
- ``AvatarStack``

### Molecules: codes, choices, confirming and allowances

- ``CouponField``
- ``NumberPad``
- ``PollOptionRow``
- ``SuggestionChips``
- ``HoldToConfirmButton``
- ``QuotaMeter``

### Molecules: conversation

- ``TimestampLine``
- ``ReceiptRow``
- ``InlineNotice``
- ``TypingIndicator``
- ``ReactionStrip``
- ``ReactionPicker``
- ``VoiceClipPlayer``
- ``TransferOverlay``
- ``SendButton``
- ``JumpButton``

### Molecules: calls

- ``ActionTile``
- ``CallHeader``
- ``CallRow``

### Molecules: measures and tables

- ``ScaleIndicator``
- ``ThresholdNote``
- ``CompletenessCard``
- ``DataTable``

### Molecules: places, contacts, the camera and settings

- ``PlaceRow``
- ``SharedContactCard``
- ``ShutterButton``
- ``ThemePicker``

### Organisms

- ``SecurityCodeCard``
