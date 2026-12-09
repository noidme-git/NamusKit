import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// The kit's one ring drawing, which the ring gauge, the progress ring and the segmented ring share.
struct RingRendererTests {
    private static let rect = CGRect(x: 0, y: 0, width: 100, height: 100)

    @Test(
        "A value's label fits the largest square inside the ring's inner circle",
        arguments: [32, 52, 80] as [CGFloat]
    )
    func labelSide(side: CGFloat) {
        let inner = side * (1 - 2 * RingMetrics.thicknessShare)
        let labelSide = RingMetrics.labelSide(side)
        #expect(abs(labelSide * labelSide * 2 - inner * inner) < 0.001)
        #expect(RingMetrics.labelSide(0) == 0)
    }

    @Test("A ring is as wide as the theme's sizes give, grown with the text up to half as large again")
    func side() {
        let compact = Theme.Sizes.standard.scaled(for: .compact)
        #expect(RingMetrics.side(.regular, sizes: .standard, textScale: 1) == 52)
        #expect(RingMetrics.side(.regular, sizes: .standard, textScale: 3) == 78)
        #expect(RingMetrics.side(.mini, sizes: compact, textScale: 0.8) == compact.ringDiameter(.mini))
    }

    @Test("An empty arc draws nothing, and a full one a closed band a tenth as thick as it's wide")
    func fullAndEmpty() {
        #expect(RingArc(start: 0, end: 0).path(in: Self.rect).isEmpty)
        #expect(RingArc(start: 0.3, end: 0.2).path(in: Self.rect).isEmpty)
        #expect(RingArc(start: .nan, end: 1).path(in: Self.rect).isEmpty)
        let full = RingArc(start: 0, end: 1).path(in: Self.rect)
        #expect(full.contains(CGPoint(x: 50, y: 5)))
        #expect(full.contains(CGPoint(x: 95, y: 50)))
        #expect(!full.contains(CGPoint(x: 50, y: 50)))
        #expect(!full.contains(CGPoint(x: 50, y: 12)))
    }

    @Test("A quarter arc runs clockwise from the top, through the right-hand side, in every layout direction")
    func direction() {
        let quarter = RingArc(start: 0, end: 0.25).path(in: Self.rect)
        let diagonal = 45 * cos(CGFloat.pi / 4)
        #expect(quarter.contains(CGPoint(x: 50 + diagonal, y: 50 - diagonal)))
        #expect(!quarter.contains(CGPoint(x: 50 - diagonal, y: 50 - diagonal)))
        #expect(!quarter.contains(CGPoint(x: 50, y: 95)))
    }

    @Test("An arc that starts part of the way round covers only its own span")
    func span() {
        // The bottom half: from a half turn past the top's quarter to three quarters.
        let arc = RingArc(start: 0.375, end: 0.625, hasRoundEnds: false).path(in: Self.rect)
        #expect(arc.contains(CGPoint(x: 50, y: 95)))
        #expect(!arc.contains(CGPoint(x: 50, y: 5)))
        #expect(!arc.contains(CGPoint(x: 95, y: 50)))
    }

    @Test("More than a whole turn draws one ring, never a second time round")
    func atMostOneTurn() {
        let once = RingArc(start: 0.1, end: 1.1).path(in: Self.rect)
        let twice = RingArc(start: 0.1, end: 2.5).path(in: Self.rect)
        #expect(once.boundingRect == twice.boundingRect)
    }

    @Test("A thickness in points stays that thick, and never passes half the ring's width", arguments: [
        (RingThickness.points(2), 100 as CGFloat, 2 as CGFloat),
        (.points(80), 100, 50),
        (.points(-3), 100, 0),
        (.share(0.1), 52, 5.2),
        (.standard, 80, 8)
    ])
    func thickness(thickness: RingThickness, side: CGFloat, points: CGFloat) {
        #expect(abs(thickness.points(side: side) - points) < 0.0001)
    }

    @Test("A thin arc is drawn just inside the ring's edge, as thick as it's given")
    func thinArc() {
        let arc = RingArc(start: 0, end: 1, thickness: .points(2)).path(in: Self.rect)
        #expect(arc.contains(CGPoint(x: 50, y: 1)))
        #expect(!arc.contains(CGPoint(x: 50, y: 3)))
    }
}
