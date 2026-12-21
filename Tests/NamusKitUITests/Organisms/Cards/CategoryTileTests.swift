import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CategoryTileTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = CategoryTileLook

    @Test("A tap is written at info, then runs the app's action; never the category's name")
    func open() {
        let log = ComponentLog()
        var opened = 0
        Look.open(isAvailable: true, events: CategoryTileEvents(log: log.log)) { opened += 1 }
        #expect(opened == 1)
        #expect(log.written == [Written(.info, "opened isAvailable=true")])
    }

    @Test("VoiceOver reads it as one button by its title, selected while it's the category shown; its picture hidden")
    func accessibility() {
        #expect(Look.accessibility(isSelected: true).traits == .isSelected)
        #expect(Look.accessibility(isSelected: false).traits == [])
        let values = AppliedAccessibilityReading.values(
            in: CategoryTile(String("Shoes"), image: ImageReference(id: "shoes"), isSelected: true) {}
                .frame(width: 120)
        )
        #expect(values.contains(Look.accessibility(isSelected: true)))
        #expect(values.contains(.hidden), "the picture says nothing the title doesn't")
    }

    @Test("Its padding, the space under its picture and its picture's shape come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = CategoryTileMetrics(CategoryTileTokens(), in: theme)
        #expect(standard.padding == theme.spacing.small)
        #expect(standard.spacing == theme.spacing.xSmall)
        #expect(standard.aspectRatio == 1)
        let custom = CategoryTileMetrics(CategoryTileTokens(padding: 4, spacing: 2, aspectRatio: 0.75), in: theme)
        #expect(custom.padding == (4 * theme.density.scale).rounded())
        #expect(custom.spacing == (2 * theme.density.scale).rounded())
        #expect(custom.aspectRatio == CGFloat(3) / 4)
        let shapeless = CategoryTileMetrics(CategoryTileTokens(aspectRatio: -2), in: theme)
        #expect(shapeless.aspectRatio == 1, "no shape: a square")
        let overridden = CategoryTileTokens(padding: 4).overridden(by: CategoryTileTokens(spacing: 2))
        #expect(overridden == CategoryTileTokens(padding: 4, spacing: 2))
    }

    @Test(
        "It draws whole in every theme, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expectDraws(
            HStack {
                CategoryTile(String("Shoes"), image: ImageReference(id: "shoes"), isSelected: true) {}
                CategoryTile(String("Home and kitchen"), image: nil) {}
            }
            .frame(width: 260)
            .padding(20),
            width: 300,
            height: 240,
            family: family,
            direction: direction
        )
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CategoryTile(String("Home and kitchen"), image: ImageReference(id: "home")) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
