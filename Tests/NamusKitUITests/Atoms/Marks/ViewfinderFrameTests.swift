import SwiftUI
import Testing
@testable import NamusKitUI

/// The corners that show where to aim a camera, or outline what it found. Drawn on nothing, 200 by 120 points with 8
/// around them, at two pixels a point, so a box given in points finds the corners and the empty sides between them.
@MainActor
struct ViewfinderFrameTests {
    static let width = 200
    static let height = 120
    /// The space the drawing leaves around the frame, in points.
    static let inset = 8

    /// `frame` drawn at ``width`` by ``height`` in `family`, light, in `direction`.
    static func drawn(
        _ frame: ViewfinderFrame,
        in family: Theme.Family,
        direction: LayoutDirection = .leftToRight
    ) throws -> Pixels {
        let sized = frame.frame(width: CGFloat(width), height: CGFloat(height))
        return try ComponentDirection.draw(sized, in: family, direction: direction)
    }

    /// A box `side` points square, `left` and `top` points into the drawing, in its pixels.
    static func box(left: Int, top: Int, side: Int = 12) -> PixelFrame {
        PixelFrame(left: left, top: top, width: side, height: side).scaled(by: 2)
    }

    /// Where each corner's bracket is drawn: a box inside each corner of the frame.
    static let corners = [
        box(left: inset, top: inset),
        box(left: inset + width - 12, top: inset),
        box(left: inset, top: inset + height - 12),
        box(left: inset + width - 12, top: inset + height - 12)
    ]

    /// Where nothing is drawn: the middle of each side, out to the drawing's edge, and the middle of the frame.
    static let clear = [
        box(left: inset + width / 2 - 10, top: 0, side: 20),
        box(left: inset + width / 2 - 10, top: 2 * inset + height - 20, side: 20),
        box(left: 0, top: inset + height / 2 - 10, side: 20),
        box(left: 2 * inset + width - 20, top: inset + height / 2 - 10, side: 20),
        box(left: inset + width / 2 - 20, top: inset + height / 2 - 20, side: 40)
    ]

    @Test("It draws the four corners, and nothing between them, either way round", arguments: Theme.Family.allCases)
    func corners(family: Theme.Family) throws {
        for direction in ComponentDirection.directions {
            let pixels = try Self.drawn(ViewfinderFrame(), in: family, direction: direction)
            for (index, corner) in Self.corners.enumerated() {
                #expect(pixels.isVisible(inside: corner), "\(family), \(direction), corner \(index)")
            }
            for (index, space) in Self.clear.enumerated() {
                #expect(!pixels.isVisible(inside: space), "\(family), \(direction), space \(index)")
            }
        }
    }

    @Test("Its lines are the theme's light ink, the same on every side", arguments: Theme.Family.allCases)
    func ink(family: Theme.Family) throws {
        let pixels = try Self.drawn(ViewfinderFrame(), in: family)
        let ink = family.theme.palette(for: .dark).primaryText
        for (index, corner) in Self.corners.enumerated() {
            let shown = corner.rows.contains { row in
                corner.columns.contains { column in pixels.shows(ink, column: column, row: row) }
            }
            #expect(shown, "\(family), corner \(index)")
        }
    }

    /// The watermark's colours, for the same reason: a camera's picture can be light or dark anywhere.
    @Test("A light ink with a dark edge, from the theme's palettes, that read against each other",
          arguments: Theme.Family.allCases)
    func look(family: Theme.Family) {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let look = ViewfinderFrameLook(
                ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(contrast: contrast))
            )
            let dark = family.theme.palette(for: Appearance(colorScheme: .dark, contrast: contrast))
            let light = family.theme.palette(for: Appearance(colorScheme: .light, contrast: contrast))
            #expect(look.ink == dark.primaryText && look.edge == light.primaryText, "\(family), \(contrast)")
            #expect(look.ink.relativeLuminance > look.edge.relativeLuminance, "the ink is lighter than its edge")
            #expect(ContrastRequirement.nonText.isMet(by: look.ink.contrastRatio(with: look.edge)), "\(family)")
        }
    }

    @Test("A chosen frame's lines are twice the theme's emphasized edge, so it's heavier", arguments: [1.0, 2.0])
    func chosen(edge: CGFloat) throws {
        #expect(ViewfinderFrameLook<SRGBColor>.lineWidth(edge: edge, isChosen: false) == edge)
        #expect(ViewfinderFrameLook<SRGBColor>.lineWidth(edge: edge, isChosen: true) == edge * 2)
        let plain = try Self.drawn(ViewfinderFrame(), in: .glass)
        let chosen = try Self.drawn(ViewfinderFrame(isChosen: true), in: .glass)
        #expect(chosen.ink > plain.ink)
    }

    /// 30 to 40 points along the top: past a 24-point bracket, inside a 60-point one.
    @Test("The app's corner length sets how far each bracket reaches, and brackets never meet")
    func cornerLength() throws {
        let along = Self.box(left: Self.inset + 30, top: 0, side: 10)
        let short = try Self.drawn(ViewfinderFrame(cornerLength: 24), in: .glass)
        let long = try Self.drawn(ViewfinderFrame(cornerLength: 60), in: .glass)
        #expect(!short.isVisible(inside: along))
        #expect(long.isVisible(inside: along))
        let tooLong = try Self.drawn(ViewfinderFrame(cornerLength: 500), in: .glass)
        for (index, space) in Self.clear.enumerated() {
            #expect(!tooLong.isVisible(inside: space), "space \(index)")
        }
    }

    @Test("VoiceOver skips it: the view around it says what's happening")
    func hidden() {
        #expect(ViewfinderFrame.accessibility.isHidden)
        #expect(AppliedAccessibilityReading.values(in: ViewfinderFrame()) == [.hidden])
    }
}
