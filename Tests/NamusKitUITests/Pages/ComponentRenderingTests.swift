import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every public component, drawn off screen in each built-in theme, light and dark: a check that each one draws
/// something, at a size, in every theme, and that each surface role draws the fill, edge and shadow its look says.
/// What each component draws is covered by the tests of its logic; this proves none comes out empty, or at zero size,
/// and no surface drops what its theme gives it.
///
/// Liquid Glass can't be drawn off screen: a hosting view's display cache comes out empty wherever there's real glass.
/// So the components and the gallery are drawn as Reduce Transparency draws them, solid, in the same shapes and sizes,
/// and the surface test leaves out what glass alone draws. What glass looks like is covered by ``SurfaceLook``'s and
/// ``GlassSurfaceColors``' tests.
@MainActor
struct ComponentRenderingTests {
    /// Right to left had no test at all, and the largest text size was tried on one component: each now renders every
    /// component, in every theme, light and dark.
    @Test(
        "Every component renders in every theme, light and dark, in both directions, at the default and largest text",
        arguments: ThemeFamily.allCases, [LayoutDirection.leftToRight, .rightToLeft]
    )
    func rendersEveryComponent(family: ThemeFamily, direction: LayoutDirection) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for colorScheme in [ColorScheme.light, .dark] {
            for textSize in [DynamicTypeSize.large, .accessibility5] {
                for sample in ComponentSample.allCases {
                    let view = ComponentSampleView(sample: sample)
                        .theme(theme)
                        .environment(\.colorScheme, colorScheme)
                        .environment(\.layoutDirection, direction)
                        .environment(\.dynamicTypeSize, textSize)
                        .environment(\._accessibilityReduceTransparency, true)
                    let drawn = "\(sample), \(colorScheme), \(direction), \(textSize)"
                    let image = try #require(OffscreenDrawing.image(of: view), "\(drawn) didn't render, or is empty")
                    let pixels = try #require(Pixels(image))
                    #expect(pixels.hasVisiblePixels, "\(drawn) rendered empty")
                }
            }
        }
    }

    @Test("The whole gallery renders in every theme", arguments: ThemeFamily.allCases)
    func rendersTheGallery(family: ThemeFamily) throws {
        let view = ComponentGallery()
            .theme(family.theme)
            .environment(\._accessibilityReduceTransparency, true)
            .frame(width: 390, height: 2_000)
        let image = try #require(OffscreenDrawing.image(of: view))
        #expect(try #require(Pixels(image)).hasVisiblePixels)
    }

    /// Its symbol was a fixed glyph the size of title type, which spilled out of a small thumbnail.
    @Test(
        "A small image placeholder keeps its symbol inside it, at every text size",
        arguments: [DynamicTypeSize.large, .accessibility5]
    )
    func smallImagePlaceholder(textSize: DynamicTypeSize) throws {
        let frame = PixelFrame(left: 24, top: 24, width: 16, height: 16)
        let view = ImagePlaceholder(.failed)
            .frame(width: CGFloat(frame.width), height: CGFloat(frame.height))
            .padding(CGFloat(frame.left))
            .theme(.solid)
            .environment(\.dynamicTypeSize, textSize)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pointWidth = frame.width + 2 * frame.left
        try #require(image.width % pointWidth == 0, "drawn at a fractional scale: \(image.width) pixels")
        let pixels = try #require(Pixels(image))
        let inside = frame.scaled(by: image.width / pointWidth)
        #expect(pixels.isVisible(inside: inside))
        #expect(!pixels.isVisible(outside: inside))
    }

    /// A theme that maps a role to nothing, or a surface that drops its fill, edge or shadow, fails here: a surface
    /// with nothing on it shows only what the theme draws for it.
    @Test(
        "Each role's surface draws its look's fill, edge and shadow, in every theme, light and dark",
        arguments: ThemeFamily.allCases, [Appearance.light, .dark]
    )
    func surfacesDrawTheirLook(family: ThemeFamily, appearance: Appearance) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for role in SurfaceRole.allCases {
            let look = SurfaceLook(SurfaceRequest(role: role), in: theme, appearance: appearance)
            let probe = try SurfaceProbe(role, theme: theme, colorScheme: appearance.colorScheme)
            let context = "\(family), \(role), \(appearance)"
            let drawsSomething = look.fill != nil || look.edge != nil || look.dimming > 0
            if case .color(let fill)? = look.fill {
                let centre = probe.pixels.colour(column: probe.frame.centre.column, row: probe.frame.centre.row)
                #expect(centre.alpha == 255 && centre.colour.isClose(to: fill), "\(context): \(centre) for \(fill)")
            } else if drawsSomething || look.liquidGlass == nil {
                // Liquid Glass can't be drawn off screen, so only what's drawn besides it is checked.
                #expect(probe.pixels.isVisible(inside: probe.frame) == drawsSomething, "\(context)")
            }
            if look.liquidGlass == nil {
                let castsShadow = !appearance.isDark && theme.elevation.shadow(level: look.elevation) != nil
                #expect(probe.pixels.isVisible(justOutside: probe.frame) == castsShadow, "\(context)")
            }
        }
    }
}

/// A surface with nothing on it, drawn off screen with space around it for its shadow.
@MainActor
private struct SurfaceProbe {
    /// Where the surface is, in points.
    static let frame = PixelFrame(left: 24, top: 24, width: 64, height: 48)

    /// The drawing's pixels.
    let pixels: Pixels
    /// Where the surface is in them.
    let frame: PixelFrame

    /// A surface in `role`, drawn in `theme` and `colorScheme`.
    init(_ role: SurfaceRole, theme: Theme, colorScheme: ColorScheme) throws {
        let view = Color.clear
            .frame(width: CGFloat(Self.frame.width), height: CGFloat(Self.frame.height))
            .surface(role)
            .padding(CGFloat(Self.frame.left))
            .theme(theme)
            .environment(\.colorScheme, colorScheme)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pointWidth = Self.frame.width + 2 * Self.frame.left
        try #require(image.width % pointWidth == 0, "drawn at a fractional scale: \(image.width) pixels")
        pixels = try #require(Pixels(image))
        frame = Self.frame.scaled(by: image.width / pointWidth)
    }
}
