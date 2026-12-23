# Themes

Choose one of the built-in theme families, or make your own, and every view in the kit follows it.

## Overview

A ``Theme`` holds every visual choice the kit's views make. Its palette comes from a ``Brand``; the rest are small
values you can mix:

| Part | What it decides |
|---|---|
| ``Theme/Surfaces`` | What each ``SurfaceRole`` is drawn with: Liquid Glass, an opaque surface at a height, a system material, or nothing but an edge |
| ``Theme/Corners`` | Four corner radii, and whether controls are capsules |
| ``Theme/Borders`` | The edge of each role at rest, of anything people act on, and of focused, invalid and selected surfaces, the tone of a focused one, and how thick a ``Separator`` is |
| ``Theme/Elevation`` | Whether raised surfaces show their height: shadows in light (the kit's, or a ``SurfaceShadow`` of your own at each height), lighter tones in dark |
| ``Theme/Density`` | How much space there is between things and inside controls, and how tall rows are |
| ``Theme/Sizes`` | The sizes controls share by control size: the padding inside buttons and chips, the side of swatches and slider thumbs, a ring's diameter |
| ``Theme/Layout`` | How screens are laid out at each width class: the margins, the gutter between columns, how many columns a grid takes, the widest readable line, and the column beside the main content on wide screens |
| ``Theme/Opacities`` | How far a pressed control dims and settles, how far disabled content fades, how faint a pulse gets, and how dark the screen behind a held item's menu goes |
| ``Theme/MotionStyle`` | How changes move: reduced, calm, standard or expressive |
| ``Theme/Haptics`` | How strongly events are answered with haptics |
| ``Theme/Components`` | How one kind of component differs from the standard look: see <doc:CustomisingOneComponent> |

Type is the brand's ``Typography``: the system font in a design, or a font family, and the weight of each ``TextRole``,
which every view that draws words takes its weight from.

Views never pick a material themselves. They ask for a role with `surface(_:isSelected:isFocused:isInvalid:isInteractive:)`,
and the theme decides what that role looks like, so one view looks right in every theme.

### Choose a built-in theme

Each family is made from your brand, so it keeps your colours and type. ``Theme/Family`` lists them, for a theme
picker or for tests that run over every family:

```swift
let brand = Brand(accent: 0x6B4FD8, typography: Typography(design: .rounded))

ContentView()
    .theme(.glass(brand: brand))
```

| Family | What it looks like | Suits |
|---|---|---|
| ``Theme/glass`` | Liquid Glass on bars, floating controls, menus and controls over media; solid content; Apple's usual corners. The default. | Apps that feel native to iOS 26 and macOS 26 |
| ``Theme/solid`` | Opaque surfaces everywhere, no blur, no shadows, small radii | Dense catalogues and lists, older devices |
| ``Theme/elevated`` | Solid cards on soft shadows, bars, sheets and menus higher; lighter tones in the dark | Product grids, feeds, summaries |
| ``Theme/outlined`` | No fills on cards, fields and chips, thin edges, more space, calm motion | Editorial pages and long profiles |
| ``Theme/immersive`` | The glass family's surfaces, with clear glass only over photos and video; large radii, lively motion | Media-first screens such as galleries and card stacks |
| ``Theme/highContrast`` | No blur or transparency, text at 7:1 in every appearance, thick edges on everything people act on, more space, no decorative motion | Accessibility first, and readers who want the strongest contrast |

Install one theme at the root of each scene, and another only where part of the app wears a different look, such as
a photo viewer:

```swift
PhotoViewer()
    .theme(.immersive(brand: brand))
```

### Make your own

Start from either initialiser and pass only the parts you want to change; the rest are the glass family's:

```swift
let theme = Theme(brand: brand, surfaces: .outlined, corners: .round, density: .compact)
```

Or start from a family and change it, since every part is a variable:

```swift
var theme = Theme.elevated(brand: brand)
theme.surfaces[.bar] = .glass(.regular)
theme.motion = .calm
```

Define a part from scratch when no preset fits:

```swift
let surfaces = Theme.Surfaces { role in
    switch role {
    case .bar, .floatingControl, .menu: .glass(.regular)
    case .overlayOnMedia: .glass(.clear.dimmed(0.55))
    case .card: .solid(elevation: 1)
    case .sheet: .systemMaterial(.thick)
    case .outgoingBubble: .tinted(.accent)
    case .background, .field, .chip, .incomingBubble: .solid(elevation: 0)
    }
}
let borders = Theme.Borders(interactive: .thin) { $0 == .field ? .thin : .none }
let theme = Theme(brand: brand, surfaces: surfaces, borders: borders, elevation: .raised)
```

A designer's own palettes go through
``Theme/init(typography:surfaces:corners:borders:elevation:density:sizes:layout:opacities:motion:haptics:components:palette:)``.
Check every theme you make in your tests with ``Theme/verify(overrides:)``, which measures the palette, every surface
role and the theme's component tokens in every appearance, and keeps glass off the content layer:

```swift
#expect(theme.verify().isEmpty)
```

A part of the app that overrides a component's tokens with `componentTokens(_:_:)` is checked the same way, with those
tokens as its `overrides`, as <doc:CustomisingOneComponent> shows.

### Lay out screens by width

A theme's ``Theme/Layout`` gives a screen its margins, the gutter between its columns, the narrowest a grid's column
may be, the widest a column of words and rows may be, and the width of a column beside the main content. Each has a
value, a ``Theme/LayoutMetrics``, for each ``Theme/WidthClass``. The width class comes from the width a screen is
given, never from the device or how it's held: compact where the system says so, as on a phone held upright, or where
a screen is given less than ``Theme/Layout/regularMinimumWidth``; regular otherwise. The kit's templates put a summary
or a gallery in a side column at a regular width, and in the one column at a compact width or at accessibility text
sizes. A panel under a screen's main view, such as the places under a place picker's map or the chat over a stream,
takes ``Theme/Layout/panelShare`` of the screen's height, and the larger ``Theme/Layout/stackedPanelShare`` at
accessibility text sizes.

```swift
var layout = Theme.Layout.standard
layout.regular.minimumColumnWidth = 220     // fewer, larger cards on wide screens
let theme = Theme(brand: brand, layout: layout)
#expect(theme.verify().isEmpty)
```

The theme's density scales the margins and gutters, as it scales all space. ``Theme/verify(overrides:)`` reports
``Theme/Problem/sideColumnTooWide`` when the side column leaves the main column narrower than a grid's narrowest column
at the narrowest regular width. Every built-in family takes ``Theme/Layout/standard``.

### What each surface role means

The roles follow Apple's two layers. Content sits on the first four and on the two bubbles; the others float above it,
the only layer Liquid Glass belongs on.

| Role | What it's for | Shape |
|---|---|---|
| ``SurfaceRole/background`` | Behind a whole screen | A rectangle |
| ``SurfaceRole/card`` | A panel of content: a card, a grouped section, a banner | The large radius |
| ``SurfaceRole/field`` | A text field or another input people type into | The medium radius |
| ``SurfaceRole/chip`` | A small control or tag: a chip, a filter, a segment | A capsule, or the small radius |
| ``SurfaceRole/bar`` | A bar of controls along an edge that the kit or the app draws: an action bar, a filter bar, a composer. The system's tab bar and toolbars keep their own Liquid Glass, tinted by the theme | A capsule, or the medium radius |
| ``SurfaceRole/floatingControl`` | A control that floats over content: a floating button, a toast | A capsule, or the medium radius |
| ``SurfaceRole/sheet`` | A sheet or a panel presented over the screen | The extra-large radius |
| ``SurfaceRole/menu`` | A menu or a popover | The large radius |
| ``SurfaceRole/overlayOnMedia`` | A control or label over photos and video | A capsule, or the medium radius |
| ``SurfaceRole/outgoingBubble`` | Something the person using the app sent, such as a message | ``BubbleShape``, or the medium radius |
| ``SurfaceRole/incomingBubble`` | Something another person sent | ``BubbleShape``, or the medium radius |

Every built-in family keeps bubbles opaque: the outgoing one in the accent's quiet colour (``Theme/SurfaceMaterial/tinted(_:)``)
and the incoming one as a card, except the outlined family, which leaves both clear with a thin edge; high contrast gives
both a thick edge. A person's own colour, for their name over their messages or a quote of theirs, comes from
``ResolvedTheme/personColor(seed:on:)``, which reads on the role's surface.

A surface coloured in a tone takes the tone's fill where it floats, as a prominent action does, and the tone's quiet
surface where it's content. A selected surface takes the accent's colours, and an accent edge where the theme outlines
selection. Fields, chips and floating controls always draw a control's edge when the theme gives one; pass
`isInteractive: true` for anything else people act on.

### Accessibility

The kit's views apply the system's settings to the theme in one place, so every family answers them the same way:

- **Increase Contrast**: the palette's increased-contrast colours, at least a thin edge on everything people act on,
  selection outlined, and clear glass turned regular.
- **Reduce Transparency**: glass and system materials turn solid; tinted glass keeps its tint as a fill.
- **Reduce Motion**: every motion style becomes ``Theme/MotionStyle/reduced``, and views that come and go fade.
- **Differentiate Without Color**: selection, and a tone that marks a state, such as a chip's, are outlined as well
  as coloured, and the states the components show by colour, such as a countdown ending soon or an invalid field,
  are marked by a symbol too.
- **Button Shapes** (Show Borders): at least a thin edge on everything people act on; a borderless icon button takes
  the edge round its shape, and a text button a line under its words.
- **Dynamic Type**: every font follows the text size; at accessibility sizes a compact density loosens, layouts
  that sit side by side stack, a screen's side column and a grid's columns become one column, and short labels wrap
  rather than being cut.

The system's own haptics setting always wins over ``Theme/Haptics``. These rules also hold over every component
override: see <doc:CustomisingOneComponent>.

Draw your own views with the same values: read ``ResolvedTheme`` from the environment, whose motion, spacing, density
and edges already follow these settings, rather than the theme as made.

```swift
@Environment(\.resolvedTheme) private var theme

withAnimation(theme.motion.animation(.standard)) { isExpanded.toggle() }
```
