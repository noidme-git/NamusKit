import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every public component, drawn off screen in each built-in theme, light and dark, left to right and right to left,
/// at the default text size and the largest: a check that each one draws something, at a size, in every theme and
/// setting, and that each surface role draws the fill, edge and shadow its look says. What each component draws is
/// covered by the tests of its logic; this proves none comes out empty, or at zero size, and no surface drops what its
/// theme gives it. The parts that run from the leading edge are drawn in both directions and checked to mirror.
///
/// Liquid Glass can't be drawn off screen: a hosting view's display cache comes out empty wherever there's real glass.
/// So the components and the gallery are drawn as Reduce Transparency draws them, solid, in the same shapes and sizes,
/// and the surface test leaves out what glass alone draws. What glass looks like is covered by ``SurfaceLook``'s and
/// ``GlassSurfaceColors``' tests.
@MainActor
struct ComponentRenderingTests {
    @Test(
        "Every component renders in every theme, light and dark, in either direction, at the default size and AX5",
        arguments: ThemeFamily.allCases, RenderSetting.allCases
    )
    func rendersEveryComponent(family: ThemeFamily, setting: RenderSetting) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for sample in ComponentSample.allCases {
            let view = ComponentSampleView(sample: sample)
                .theme(theme)
                .environment(\.colorScheme, setting.colorScheme)
                .environment(\.layoutDirection, setting.layoutDirection)
                .environment(\.dynamicTypeSize, setting.textSize)
                .environment(\._accessibilityReduceTransparency, true)
            let image = try #require(OffscreenDrawing.image(of: view), "\(sample) didn't render, or at zero size")
            let pixels = try #require(Pixels(image))
            #expect(pixels.hasVisiblePixels, "\(sample) rendered empty")
        }
    }

    /// Where `colour` shows in a drawing of `view` in `direction`: how many of its pixels fall in the first third of
    /// its width, the left, and how many in the last third, the right.
    private static func thirds(
        of view: some View,
        in direction: LayoutDirection,
        showing colour: SRGBColor
    ) throws -> (left: Int, right: Int) {
        let image = try #require(OffscreenDrawing.image(of: view.environment(\.layoutDirection, direction)))
        let pixels = try #require(Pixels(image))
        let third = pixels.width / 3
        return (
            pixels.count(of: colour, inColumns: 0..<third),
            pixels.count(of: colour, inColumns: (pixels.width - third)..<pixels.width)
        )
    }

    @Test(
        "A half-full rating symbol fills from the leading edge: the left left to right, the right right to left",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func ratingSymbolMirrors(direction: LayoutDirection) throws {
        let fill = Theme.solid.palette(for: .light).warning.text
        let view = RatingSymbol(fill: 0.5, size: .input)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let filled = try Self.thirds(of: view, in: direction, showing: fill)
        let leading = direction == .leftToRight ? filled.left : filled.right
        let trailing = direction == .leftToRight ? filled.right : filled.left
        #expect(leading > 0)
        #expect(trailing == 0)
    }

    @Test(
        "A capacity gauge's bar fills from the leading edge: the left left to right, the right right to left",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func capacityGaugeMirrors(direction: LayoutDirection) throws {
        let fill = Theme.solid.palette(for: .light).accent.text
        let view = Gauge(value: 0.25) {
            EmptyView()
        }
        .gaugeStyle(.capacity)
        .frame(width: 240)
        .theme(.solid)
        .environment(\.colorScheme, .light)
        let filled = try Self.thirds(of: view, in: direction, showing: fill)
        let leading = direction == .leftToRight ? filled.left : filled.right
        let trailing = direction == .leftToRight ? filled.right : filled.left
        #expect(leading > 0)
        #expect(trailing == 0)
    }

    @Test(
        "A flow lays its views from the leading edge: the first left of the second, or right of it right to left",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func flowStackMirrors(direction: LayoutDirection) throws {
        let first = SRGBColor(red: 255, green: 0, blue: 0)
        let second = SRGBColor(red: 0, green: 0, blue: 255)
        let view = FlowStack {
            Color(first).frame(width: 40, height: 20)
            Color(second).frame(width: 40, height: 20)
        }
        .theme(.solid)
        .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pixels = try #require(Pixels(image))
        let firstColumn = try #require(pixels.centreColumn(of: first))
        let secondColumn = try #require(pixels.centreColumn(of: second))
        #expect(direction == .leftToRight ? firstColumn < secondColumn : firstColumn > secondColumn)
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

    /// A state the kit shows by colour, drawn as a sample, and the colour its mark is drawn in.
    enum ColourState: String, CaseIterable, CustomTestStringConvertible {
        case tonedChip
        case countdownEndingSoon
        case invalidField

        var testDescription: String {
            rawValue
        }

        /// Monday, 30 November 2026, 00:53 UTC: the moment the countdown is drawn at, so it never reads the clock.
        private static let moment = Date(timeIntervalSince1970: 1_796_000_000)

        /// The colour the state's extra mark is drawn in, in the solid family's light palette.
        var markColour: SRGBColor {
            let palette = Theme.solid.palette(for: .light)
            return switch self {
            case .tonedChip: palette.success.text
            case .countdownEndingSoon: palette.warning.text
            case .invalidField: palette.danger.text
            }
        }

        /// The state's sample.
        @MainActor @ViewBuilder var view: some View {
            switch self {
            case .tonedChip:
                Chip(Text(verbatim: "Hiking"), tone: .success)
            case .countdownEndingSoon:
                CountdownFace(
                    now: Self.moment,
                    end: Self.moment.addingTimeInterval(30 * 60),
                    warning: 60 * 60,
                    endedText: Text(verbatim: "Ended")
                )
            case .invalidField:
                TextField(text: .constant("ada@")) { Text(verbatim: "Email") }
                    .fieldSurface(isInvalid: true)
                    .frame(width: 240)
            }
        }
    }

    /// The last hour of a countdown, a reaction a person gave and an invalid field against a focused one differed only
    /// in colour.
    @Test(
        "With Differentiate Without Color, a state shown by colour draws a mark it doesn't draw without it",
        arguments: ColourState.allCases
    )
    func differentiatesWithoutColor(state: ColourState) throws {
        func markPixels(differentiatesWithoutColor: Bool) throws -> Int {
            let view = state.view
                .padding(8)
                .theme(.solid)
                .environment(\.colorScheme, .light)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: view))
            let pixels = try #require(Pixels(image))
            return pixels.count(of: state.markColour, inColumns: 0..<pixels.width)
        }
        #expect(try markPixels(differentiatesWithoutColor: true) > markPixels(differentiatesWithoutColor: false))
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
        let side = Theme.Density.regular.gaugeDiameter(.regular)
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
            let square = Int(RingGaugeMetrics.labelSide(side)) - 4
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

/// How a component is drawn: its appearance, its reading direction, and its text size.
struct RenderSetting: Sendable, CaseIterable, CustomTestStringConvertible {
    let colorScheme: ColorScheme
    let layoutDirection: LayoutDirection
    let textSize: DynamicTypeSize

    /// Light and dark, left to right and right to left, at the default text size and the largest accessibility one,
    /// in four settings that hold every pair of those: each family is drawn in each appearance, each direction and
    /// each size, and each direction at each size, in half the drawings of every combination.
    static let allCases = [
        RenderSetting(colorScheme: .light, layoutDirection: .leftToRight, textSize: .large),
        RenderSetting(colorScheme: .light, layoutDirection: .rightToLeft, textSize: .accessibility5),
        RenderSetting(colorScheme: .dark, layoutDirection: .leftToRight, textSize: .accessibility5),
        RenderSetting(colorScheme: .dark, layoutDirection: .rightToLeft, textSize: .large)
    ]

    var testDescription: String {
        "\(colorScheme == .dark ? "dark" : "light"), "
            + "\(layoutDirection == .rightToLeft ? "right to left" : "left to right"), "
            + "\(textSize == .large ? "default size" : "AX5")"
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
