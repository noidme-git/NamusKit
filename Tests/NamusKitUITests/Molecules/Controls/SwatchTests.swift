import SwiftUI
import Testing
@testable import NamusKitUI

struct SwatchTests {
    private static let baseSide = Theme.Sizes.standard.controlSide(.regular)

    private static func metrics(borders: Theme.Borders = .standard, displayScale: CGFloat = 2) -> SwatchMetrics {
        SwatchMetrics(
            baseSide: baseSide,
            textScale: 1,
            borders: borders,
            spacing: Theme.Density.regular.spacing,
            displayScale: displayScale
        )
    }

    @Test("A swatch keeps room for its ring around the colour, selected or not")
    func metrics() {
        let metrics = Self.metrics()
        #expect(metrics.faceSide == Self.baseSide)
        #expect(metrics.ringWidth == 2)
        #expect(metrics.gap == 2)
        #expect(metrics.ringInset == 4)
        #expect(metrics.side == Self.baseSide + 8)
    }

    @Test("A swatch grows with larger text, up to half as large again", arguments: [
        (CGFloat(0.8), CGFloat(28)), (1, 28), (1.25, 35), (4, 42), (.infinity, 28)
    ])
    func growth(textScale: CGFloat, faceSide: CGFloat) {
        let metrics = SwatchMetrics(
            baseSide: Self.baseSide,
            textScale: textScale,
            borders: .standard,
            spacing: Theme.Density.regular.spacing,
            displayScale: 2
        )
        #expect(metrics.faceSide == faceSide)
    }

    @Test("Its edge is at least a hairline, and as thick as the theme's edge on what people act on")
    func edgeWidth() {
        #expect(Self.metrics(displayScale: 3).edgeWidth == 1.0 / 3)
        #expect(Self.metrics(borders: .highContrast, displayScale: 3).edgeWidth == 2)
    }

    @Test("The strike's halo is a thin edge wider than the line on each side")
    func strike() {
        let metrics = Self.metrics()
        #expect(metrics.strikeHaloWidth == metrics.strikeWidth + 2)
    }

    @Test("The ring is the accent's text colour, or the kit's disabled colour; the edge is the outline")
    func colours() {
        let palette = Theme.glass.palette(for: .dark)
        let enabled = SwatchLook(isEnabled: true, in: palette)
        #expect(enabled.ring == palette.accent.text)
        #expect(enabled.edge == palette.outline)
        #expect(enabled.strike == palette.secondaryText)
        #expect(enabled.strikeHalo == palette.background)
        #expect(SwatchLook(isEnabled: false, in: palette).ring == palette.secondaryText)
    }

    @Test("Its ring and edge show on every surface, and its strike reads on its halo, for every brand and appearance")
    func coloursShow() {
        for testCase in ContrastCases.cases {
            for isEnabled in [true, false] {
                let look = SwatchLook(isEnabled: isEnabled, in: testCase.palette)
                for surface in testCase.surfaces {
                    #expect(testCase.nonText.isMet(by: look.ring.contrastRatio(with: surface)), "\(testCase.name)")
                    #expect(testCase.nonText.isMet(by: look.edge.contrastRatio(with: surface)), "\(testCase.name)")
                }
                let strike = look.strike.contrastRatio(with: look.strikeHalo)
                #expect(testCase.nonText.isMet(by: strike), "\(testCase.name)")
            }
        }
    }

    @Test("The strike runs from the bottom-left corner to the top-right one, as a slash does")
    func strikeDirection() {
        var points: [CGPoint] = []
        SwatchStrike().path(in: CGRect(x: 0, y: 0, width: 10, height: 10)).forEach { element in
            switch element {
            case .move(let point), .line(let point): points.append(point)
            default: Issue.record("The strike is one straight line")
            }
        }
        #expect(points == [CGPoint(x: 0, y: 10), CGPoint(x: 10, y: 0)])
    }

    @Test("A swatch grows by the kit's rule for it: up to half as large again")
    func growthRule() {
        #expect(SwatchMetrics.growth == .halfAgain)
    }
}
