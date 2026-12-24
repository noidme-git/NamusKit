import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct BannerStyleTests {
    @Test("A card is the card role in its tone, rounded by the medium radius; a bar is the bar role, square")
    func surfaces() {
        let corners = ResolvedTheme(theme: .solid, settings: .standard).corners
        let card = BannerStyle.card.surface(tone: .warning)
        #expect(card.role == .card)
        #expect(card.tint == .warning)
        #expect(BannerStyle.card.shape(corners: corners).kind == .roundedRectangle(radius: corners.medium))
        let bar = BannerStyle.bar.surface(tone: .warning)
        #expect(bar.role == .bar)
        #expect(bar.tint == nil, "the theme's own colours, so the words read on it")
        #expect(BannerStyle.bar.shape(corners: corners).kind == .rectangle)
    }

    @Test("Banners are cards unless a view says otherwise")
    func standard() {
        #expect(EnvironmentValues().bannerStyle == .card)
        var environment = EnvironmentValues()
        environment.bannerStyle = .bar
        #expect(environment.bannerStyle == .bar)
    }

    @Test(
        "A bar fills its corners and spans its width; a card's corners are rounded, in every theme",
        arguments: Theme.Family.allCases
    )
    func corners(family: Theme.Family) throws {
        func banner(_ style: BannerStyle) -> some View {
            Banner(String("Waiting for network"), systemImage: "wifi.exclamationmark", tone: .warning)
                .bannerStyle(style)
                .frame(width: 240)
        }
        // The top leading corner of the banner, inside the drawing's 8-point margin, at two pixels a point.
        let corner = 8 * 2
        let bar = try ComponentDirection.draw(banner(.bar), in: family, direction: .leftToRight)
        #expect(bar.colour(column: corner, row: corner).alpha == 255, "\(family)")
        let card = try ComponentDirection.draw(banner(.card), in: family, direction: .leftToRight)
        #expect(card.colour(column: corner, row: corner).alpha < 255, "\(family)")
    }

    @Test("A bar banner reads, logs and announces as a card does")
    func sameWords() {
        let bar = Banner(String("Offline"), tone: .warning).bannerStyle(.bar)
        let applied = AppliedAccessibilityReading.values(in: bar.frame(width: 240))
        #expect(applied.contains(Banner<EmptyView>.accessibility))
        #expect(applied.contains(Banner<EmptyView>.wordsAccessibility))
    }

    @Test(
        "A bar's words lead: on the left left to right, the right right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let bar = Banner(ComponentDirection.probe(ComponentDirection.red), systemImage: "wifi.slash", tone: .warning)
            .bannerStyle(.bar)
            .frame(width: 300)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: bar,
            family: family,
            direction: direction
        )
    }
}
