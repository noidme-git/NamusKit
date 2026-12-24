import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The typing dots: their turns, their stillness where motion is reduced, their sizes, and the side they start from.
struct TypingDotsTests {
    static let now = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("Where motion is reduced the dots stand still and fully bright", arguments: Theme.Family.allCases)
    func stillWithReducedMotion(family: Theme.Family) {
        let reduced = ResolvedTheme(theme: family.theme, settings: AccessibilityPreferences(reducesMotion: true))
        #expect(reduced.pulse == nil)
        let dots = TypingDotsLook.dots(at: Self.now, pulse: reduced.pulse)
        #expect(dots == Array(repeating: TypingDotsLook.Dot(opacity: 1, rise: 0), count: TypingDotsLook.count))
    }

    @Test("Each dot takes its turn a third of a pulse after the one before it, rising as it brightens",
          arguments: [Theme.MotionStyle.calm, .standard, .expressive])
    func turns(motion: Theme.MotionStyle) throws {
        let pulse = try #require(ResolvedTheme(theme: Theme(motion: motion), settings: .standard).pulse)
        let dots = TypingDotsLook.dots(at: Self.now, pulse: pulse)
        #expect(dots.count == 3)
        for (index, dot) in dots.enumerated() {
            let behind = Self.now.addingTimeInterval(-pulse.period * Double(index) / 3)
            #expect(dot == TypingDotsLook.dots(at: behind, pulse: pulse)[0])
            #expect(dot.opacity >= pulse.minimumOpacity && dot.opacity <= 1)
            #expect(dot.rise >= 0 && dot.rise <= 1)
        }
        let later = TypingDotsLook.dots(at: Self.now.addingTimeInterval(pulse.period / 4), pulse: pulse)
        #expect(later != dots, "the dots move")
    }

    @Test("A dot is an indicator dot's size, growing with the text up to twice it; the gaps and rise are the theme's")
    func sizes() {
        let metrics = TypingDotsMetrics(spacing: Theme.Density.regular.spacing, textScale: 1)
        #expect(metrics.diameter == IndicatorDot.Size.regular.diameter)
        #expect(metrics.gap == Theme.Density.regular.spacing.xSmall)
        #expect(metrics.rise == Theme.Density.regular.spacing.xxSmall)
        #expect(metrics.width == 3 * metrics.diameter + 2 * metrics.gap)
        #expect(metrics.height == metrics.diameter + metrics.rise)
        let third = CGRect(x: 2 * (metrics.diameter + metrics.gap), y: 0, width: 8, height: 8)
        #expect(metrics.rect(of: 2, rise: 1) == third)
        #expect(metrics.rect(of: 0, rise: 0).minY == metrics.rise)
        let largest = TypingDotsMetrics(spacing: Theme.Density.regular.spacing, textScale: 5)
        #expect(largest.diameter == 2 * metrics.diameter)
    }

    @Test("The dots are the palette's colour for marks, which reads on both bubbles")
    func colour() {
        for family in Theme.Family.allCases {
            let theme = family.theme
            for appearance in Appearance.allCases {
                let icon = theme.palette(for: appearance).icon
                let increased = appearance.isIncreasedContrast || family == .highContrast
                let needed: ContrastRequirement = increased ? .enhancedLargeText : .nonText
                for role in BubbleSurfaceTests.bubbles {
                    for background in BubbleSurfaceTests.backgrounds(role, theme: theme, appearance: appearance) {
                        #expect(needed.isMet(by: icon.contrastRatio(with: background)), "\(family), \(appearance)")
                    }
                }
            }
        }
    }

    @Test("VoiceOver skips the dots: the view around them says who is typing")
    @MainActor
    func reading() {
        #expect(TypingDots.accessibility == .hidden)
    }

    /// Right to left was claimed, not drawn: the dots' turns must start at the leading edge in either direction.
    @Test("The first dot is at the leading edge: on the left, and on the right in a right-to-left layout",
          arguments: [LayoutDirection.leftToRight, .rightToLeft])
    @MainActor
    func firstDotLeads(direction: LayoutDirection) throws {
        let metrics = TypingDotsMetrics(spacing: Theme.Density.regular.spacing, textScale: 1)
        let resting = TypingDotsLook.Dot(opacity: 1, rise: 0)
        let risen = TypingDotsLook.Dot(opacity: 1, rise: 1)
        let view = TypingDotsCanvas(dots: [risen, resting, resting], metrics: metrics, color: .red)
            .environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: view))
        let pixels = try #require(Pixels(image))
        let scale = Double(image.width) / metrics.width
        // Only the risen first dot reaches into the band it rises through.
        let row = Int(metrics.rise * scale / 2)
        let drawn = (0..<pixels.width).filter { pixels.colour(column: $0, row: row).alpha > 0 }
        let third = pixels.width / 3
        #expect(!drawn.isEmpty)
        if direction == .leftToRight {
            #expect(drawn.allSatisfy { $0 < third }, "\(drawn)")
        } else {
            #expect(drawn.allSatisfy { $0 >= pixels.width - third }, "\(drawn)")
        }
    }
}
