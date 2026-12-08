# ``NamusKitUI``

A design system for SwiftUI apps: tokens, themes made from a brand, Liquid Glass surfaces, and accessible components.

## Overview

An app describes itself in a ``Brand``: an accent colour, its status colours, neutral or tinted surfaces, and its
type. A ``Theme`` works out the rest: a palette for light and dark, at standard and increased contrast, in which every
text colour reads on every surface at WCAG AA (AAA with Increase Contrast). A colour that already reads is kept
exactly; any other keeps its hue and moves only its lightness.

The components read the theme from the environment, follow Dynamic Type through the system's text styles, name
themselves to VoiceOver, take taps over Apple's minimum area, and calm their motion with Reduce Motion. Glass surfaces
are Apple's Liquid Glass, solid with Reduce Transparency.

The kit depends on nothing but Apple's frameworks, on iOS 26 and macOS 26.

### Getting started

Make a theme from your brand once, and install it at the root of each scene:

```swift
@main
struct ExampleApp: App {
    private let theme = Theme(brand: Brand(accent: 0x5B4BEB, typography: Typography(design: .rounded)))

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

ListRow(Text(contact.name), subtitle: Text(contact.status)) {
    Avatar(contact.name, colorSeed: contact.id)
} trailing: {
    Badge(count: contact.unread)
}

Toggle("Unread", isOn: $showsUnreadOnly).toggleStyle(.chip)
```

Put floating controls on glass, and check your brand's palette in your own tests:

```swift
controls.glassSurface(.regular.interactive(), in: .capsule)

#expect(Theme(brand: brand).contrastFailures().isEmpty)
```

### Keeping views still

A theme is one reference to palettes and fonts made once, and two themes from equal brands are equal, so a root that
updates often hands down equal values and nothing below it is drawn again. Build a theme once (a `static let` or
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

- ``GlassSurfaceStyle``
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
