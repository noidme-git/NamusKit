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
    @Test(
        "Every component renders in every theme, light and dark, in both directions, and at the largest text size",
        arguments: ThemeFamily.allCases, Drawing.all
    )
    func rendersEveryComponent(family: ThemeFamily, drawing: Drawing) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for sample in ComponentSample.allCases {
            let view = ComponentSampleView(sample: sample)
                .theme(theme)
                .environment(\.colorScheme, drawing.colorScheme)
                .environment(\.layoutDirection, drawing.layoutDirection)
                .environment(\.dynamicTypeSize, drawing.textSize)
                .environment(\._accessibilityReduceTransparency, true)
            let image = try #require(OffscreenDrawing.image(of: view), "\(sample) didn't render, or at zero size")
            let pixels = try #require(Pixels(image))
            #expect(pixels.hasVisiblePixels, "\(sample) rendered empty")
        }
    }

    /// A row's mark is drawn at its leading edge: right-to-left layouts would put it on the wrong side if it were drawn
    /// from the left.
    @Test("A selecting row's mark comes in at the leading edge: the left, or the right in right-to-left languages")
    func selectableRowMirrors() throws {
        func markColumns(_ direction: LayoutDirection) throws -> (columns: ClosedRange<Int>, width: Int) {
            // Nothing but the mark draws: the row's content is clear.
            let view = Color.clear
                .frame(width: 200, height: 24)
                .selectableRow(isSelecting: true, isSelected: .constant(true))
                .theme(.solid)
                .environment(\.layoutDirection, direction)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            let columns = (0..<pixels.width).filter { column in
                (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
            }
            return (try #require(columns.first)...(try #require(columns.last)), pixels.width)
        }
        let leftToRight = try markColumns(.leftToRight)
        #expect(leftToRight.columns.upperBound < leftToRight.width / 2)
        let rightToLeft = try markColumns(.rightToLeft)
        #expect(rightToLeft.columns.lowerBound > rightToLeft.width / 2)
    }

    @Test("A segmented ring with no items draws nothing, and with items draws inside the square it's given")
    func segmentedRingDraws() throws {
        func image(_ seen: [Bool]) throws -> Pixels {
            let view = SegmentedRing(seen: seen)
                .frame(width: 40, height: 40)
                .padding(8)
                .theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: view))
            return try #require(Pixels(image))
        }
        #expect(try !image([]).hasVisiblePixels)
        let ring = try image([false, true, false])
        let scale = ring.width / 56
        let square = PixelFrame(left: 8, top: 8, width: 40, height: 40).scaled(by: scale)
        #expect(ring.isVisible(inside: square))
        #expect(!ring.isVisible(outside: square))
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

    /// At the mini size the value had 16 points, padded inside a 32-point ring, and "100%" showed as "1…".
    @Test("A ring's value shows inside the ring's inner square, and not at all where it can't fit even shrunk")
    func ringValueFits() throws {
        let side = Theme.Density.regular.ringDiameter(.regular)
        func drawsInside(_ value: String) throws -> Bool {
            let view = Gauge(value: 0) {
                EmptyView()
            } currentValueLabel: {
                Text(verbatim: value)
            }
            .gaugeStyle(.ring)
            .theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: view))
            try #require(image.width % Int(side) == 0, "drawn at a fractional scale: \(image.width) pixels")
            // The empty ring is drawn only past the inner circle, so inside the square in it only the value draws.
            let square = Int(RingMetrics.labelSide(side)) - 4
            let inset = (Int(side) - square) / 2
            let frame = PixelFrame(left: inset, top: inset, width: square, height: square)
            return try #require(Pixels(image)).isVisible(inside: frame.scaled(by: image.width / Int(side)))
        }
        #expect(try drawsInside("100%"))
        #expect(try !drawsInside("100% of the profile is complete"))
    }

    /// The cover chose its layout by each one's ideal width, a label's whole line, so on a photo narrower than that
    /// only the lock showed.
    @Test("A concealed photo about 160 points square shows its label under the lock, wrapped to its width")
    func concealedLabelShows() throws {
        func coverRows(width: CGFloat, height: CGFloat) throws -> Int {
            // Nothing but the cover draws: the hidden content is clear, and the solid family casts no shadow.
            let view = Color.clear
                .frame(width: width, height: height)
                .concealed(true, label: Text(verbatim: "Visible once you accept their request"))
                .theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: view))
            return try #require(Pixels(image)).visibleRows.count
        }
        let lockAlone = try coverRows(width: 160, height: 40)
        #expect(lockAlone > 0)
        #expect(try coverRows(width: 160, height: 160) > lockAlone)
    }

    /// SwiftUI's blur isn't clipped to the view: a hidden line of text spread its colours over the rows around it.
    @Test("A concealed view's blur and cover stay inside it, and a shown one draws past its edges as it would")
    func concealedStaysInside() throws {
        let frame = PixelFrame(left: 40, top: 40, width: 200, height: 20)
        func drawn(isConcealed: Bool) throws -> (pixels: Pixels, frame: PixelFrame) {
            let view = Color.red
                .frame(width: CGFloat(frame.width), height: CGFloat(frame.height))
                .shadow(color: .red, radius: 8)
                .concealed(isConcealed, label: Text(verbatim: "Shared after you connect"))
                .padding(CGFloat(frame.left))
                .theme(.solid)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pointWidth = frame.width + 2 * frame.left
            try #require(image.width % pointWidth == 0, "drawn at a fractional scale: \(image.width) pixels")
            return (try #require(Pixels(image)), frame.scaled(by: image.width / pointWidth))
        }
        let hidden = try drawn(isConcealed: true)
        #expect(hidden.pixels.isVisible(inside: hidden.frame))
        #expect(!hidden.pixels.isVisible(outside: hidden.frame))
        let shown = try drawn(isConcealed: false)
        #expect(shown.pixels.isVisible(outside: shown.frame), "the shown view's shadow was cut")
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

/// The conditions every component is drawn in: an appearance, a layout direction and a text size.
struct Drawing: Sendable, CustomTestStringConvertible {
    let colorScheme: ColorScheme
    let layoutDirection: LayoutDirection
    let textSize: DynamicTypeSize

    /// Light and dark, each left to right and right to left, at the default text size; and light, each way, at the
    /// largest accessibility size.
    static let all: [Drawing] = [ColorScheme.light, .dark].flatMap { colorScheme in
        LayoutDirection.allCases.map { Drawing(colorScheme: colorScheme, layoutDirection: $0, textSize: .large) }
    } + LayoutDirection.allCases.map { Drawing(colorScheme: .light, layoutDirection: $0, textSize: .accessibility5) }

    var testDescription: String {
        "\(colorScheme), \(layoutDirection), \(textSize)"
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
