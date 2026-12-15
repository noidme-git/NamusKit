# ``NamusKitRendererTesting``

See what NamusKitRenderer draws for a Namus app, as text, without a screen: for an app's tests and for tools.

## Overview

> Important: This kit is for test targets and tools only. Link it to your test targets or a command-line tool, never
> to an app, extension or framework that ships.

``RenderTree`` outlines a screen as the renderer resolves it: each node it draws, in order, with its properties, its
modifiers and what VoiceOver reads, the rows a `ForEach` draws, the phase a data source is in, and a fallback where
one is drawn. It walks the same resolution the renderer's views draw from, so an outline kept in a file beside a test
(a golden) pins what a definition means on screen without depending on pixels: a property that loses its value, a
fallback, a row dropped or an `if` that flips shows as a changed line.

The kit sits beside the renderer rather than in NamusKitTesting: NamusKitTesting is imported by the tests of every
kit, which would then all build the renderer, and only by test targets, which would leave tools without it.

## Getting started

Add the kit to your test target, or to a tool:

```swift
.testTarget(
    name: "MyAppTests",
    dependencies: ["MyApp", .product(name: "NamusKitRendererTesting", package: "NamusKit")]
)
```

### Pin a screen's outline

Load the app as the app does, give the renderer the data its sources would show, and compare the outline with the
one a person read and kept:

```swift
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting
import Testing

@MainActor
@Test func theProductScreenShowsItsPriceAndItsButton() async throws {
    let app = try await AppLoader(vocabulary: vocabulary).load(from: testBundle)
    let configuration = RendererConfiguration(
        strings: BundleStringTable(bundle: testBundle),
        data: InMemoryDataSources(states: ["store.product": [.loaded(sampleProduct)]])
    )
    let tree = RenderTree(app: app, configuration: configuration)
    let outline = await tree.outline(of: "product", arguments: ["productID": .string("p-1")])
    #expect(outline == (try String(contentsOf: goldenURL, encoding: .utf8)))
}
```

``RenderTree/Settings`` outlines the same screen right to left, dark, at the largest text size or in another locale,
in SwiftUI's own values, which reach formulas under `env` as a host's environment does. An outline names the theme's
tokens, never colours or shapes, so it's the same in every theme family.

## Topics

### Outlining

- ``RenderTree``
- ``RenderTree/Settings``
