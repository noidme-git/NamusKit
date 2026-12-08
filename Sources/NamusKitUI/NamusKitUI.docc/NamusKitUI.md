# ``NamusKitUI``

A design system for SwiftUI apps: tokens, themes made from a brand, Liquid Glass surfaces, and accessible components.

## Overview

An app describes itself in a ``Brand``: an accent colour, its status colours, neutral or tinted surfaces, and its
type. A ``Theme`` works out the rest: a palette for light and dark, at standard and increased contrast, in which every
text colour reads on every surface at WCAG AA (AAA with Increase Contrast). A colour that already reads is kept
exactly; any other keeps its hue and moves only its lightness. An app with a designer's own colours makes its theme
from palettes drawn by hand instead, with ``Theme/init(typography:palette:)``, and checks them with
``Theme/contrastFailures()``.

The components read the theme from the environment, follow Dynamic Type through the system's text styles, name
themselves to VoiceOver, and take taps over Apple's minimum area. With Reduce Motion they stop settling when pressed
and change with a short ease instead of a spring; views that come and go with `motionTransition(_:)` fade instead
of moving. Glass surfaces are Apple's Liquid Glass, solid with Reduce Transparency.

The kit depends on nothing but Apple's frameworks, on iOS 26 and macOS 26.

### Getting started

Make a theme from your brand once, and install it at the root of each scene:

```swift
@main
struct ExampleApp: App {
    private let theme = Theme(brand: Brand(accent: 0x6B4FD8, typography: Typography(design: .rounded)))

    var body: some Scene {
        WindowGroup {
            ContentView().theme(theme)
        }
    }
}
```

Draw with the theme's palette and the kit's tokens. The palette's colours follow the appearance they're drawn in:

```swift
struct Summary: View {
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: Spacing.xSmall) {
            Text("Storage").textStyle(.headline)
            Text("12 GB of 64 GB used").foregroundStyle(theme.palette.secondaryText)
        }
        .padding(Spacing.large)
        .background(theme.palette.surface, in: .rect(cornerRadius: CornerRadius.large))
    }
}
```

Use the components and styles:

```swift
Button("Continue") { next() }
    .buttonStyle(.primary)

IconButton("Share", systemImage: "square.and.arrow.up", style: .glassSurface) { share() }

ListRow(contact.name, subtitle: Text(contact.status)) {
    Avatar(contact.name, colorSeed: contact.id)
} trailing: {
    Badge(count: contact.unread)
}

Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)

EmptyState("No Messages", systemImage: "tray", description: Text("New messages appear here."))
```

Put floating controls on glass, and check your brand's palette in your own tests:

```swift
controls.glassSurface(.regular.interactive(), in: .capsule)

#expect(Theme(brand: brand).contrastFailures().isEmpty)
```

### Words

Every component takes its words as SwiftUI's own views do. Its title, or its name for VoiceOver, comes first and
unlabelled: a `LocalizedStringKey`, looked up in the app's main bundle; a `LocalizedStringResource`, from any bundle,
such as a package's own `#bundle`; or a string shown as it is, such as a person's name. The molecules, whose titles
are often formatted or styled, also take a `Text`. Any further words are labelled `Text` values: a row's `subtitle:`,
an empty state's `description:` (as `ContentUnavailableView` calls it) and a banner's `message:` (as TipKit's tips
call it).

```swift
ListRow("Wi-Fi")                                               // the app's own string
ListRow(LocalizedStringResource("Storage", bundle: #bundle))  // a package's string
ListRow(contact.name)                                          // shown as it is
ListRow(Text(lastSeen, style: .relative))                      // formatted
```

The kit's own few words, the name of a banner's close button and a badge's count above its maximum, are in its
String Catalog, in English, Hindi, Tamil and Telugu. To add a language, add it to every word in
`Sources/NamusKitUI/Resources/Localizable.xcstrings`; the tests check that every word has the same languages.

### Keeping views still

A theme is one reference to palettes and fonts made once, and two themes that draw the same are equal (the same type
and the same colours in every appearance, as two themes from equal brands have), so a root that updates often hands
down equal values and nothing below it is drawn again. Build a theme once (a `static let` or
`@State`), not in a view's `body`. Views read it through the single environment value `\.theme`, which only
`.theme(_:)` sets.

## Topics

### Themes

- ``Theme``
- ``Brand``
- ``Typography``
- ``Palette``
- ``ToneColors``
- ``Tone``
- ``Appearance``

### Colour and contrast

- ``SRGBColor``
- ``ContrastRequirement``
- ``ContrastFailure``

### Tokens

- ``Spacing``
- ``CornerRadius``
- ``Motion``
- ``HitArea``
- ``AvatarSize``

### Glass

- ``GlassSurface``
- ``GlassSurfaceButtonStyle``

### Buttons

- ``PrimaryButtonStyle``
- ``SecondaryButtonStyle``
- ``IconButton``

### Components

- ``Avatar``
- ``Badge``
- ``Chip``
- ``ChipToggleStyle``
- ``ListRow``
- ``Banner``
- ``EmptyState``
