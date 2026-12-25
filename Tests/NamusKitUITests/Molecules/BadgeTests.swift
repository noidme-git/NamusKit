import Foundation
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

struct BadgeTests {
    /// A count, the largest the badge shows, and what it shows.
    struct CountCase {
        var count: Int
        var maximum = 99
        var shown: BadgeCount
    }

    @Test("A count badge shows nothing, the count, or the maximum with a plus sign", arguments: [
        CountCase(count: 0, shown: .hidden),
        CountCase(count: -3, shown: .hidden),
        CountCase(count: 1, shown: .exact(1)),
        CountCase(count: 99, shown: .exact(99)),
        CountCase(count: 100, shown: .overflow(maximum: 99)),
        CountCase(count: 12_345, shown: .overflow(maximum: 99)),
        CountCase(count: 9, maximum: 9, shown: .exact(9)),
        CountCase(count: 10, maximum: 9, shown: .overflow(maximum: 9)),
        CountCase(count: Int.max, maximum: 999, shown: .overflow(maximum: 999))
    ])
    func counts(of testCase: CountCase) {
        #expect(BadgeCount(count: testCase.count, maximum: testCase.maximum) == testCase.shown)
    }

    @Test("A discount badge shows whole percents, rounded down, from 1% to 100%", arguments: [
        ("0.5", 50),
        ("0.339", 33),
        ("0.01", 1),
        ("1", 100),
        ("0.009", nil),
        ("0", nil),
        ("1.5", nil),
        ("-0.2", nil)
    ])
    func discountPercent(fraction: String, percent: Int?) throws {
        let fraction: Decimal = try #require(Decimal(string: fraction))
        #expect(Badge.discountPercent(fraction) == percent)
    }

    @Test("A discount badge for no fraction shows nothing")
    func noDiscount() {
        #expect(Badge.discountPercent(nil) == nil)
    }

    @Test("A discount written as a floating-point literal shows the percent it was written as")
    func floatingPointDiscount() {
        #expect(Badge.discountPercent(0.57) == 57)
        #expect(Badge.discountPercent(0.29) == 29)
    }

    @Test("A discount badge shows the discount a price's fraction gives")
    func discountFromPrices() {
        let price = Price(amount: 499, currencyCode: "INR")
        #expect(Badge.discountPercent(price.discountFraction(from: Price(amount: 999, currencyCode: "INR"))) == 50)
        #expect(Badge.discountPercent(price.discountFraction(from: Price(amount: 500, currencyCode: "INR"))) == nil)
    }

    @Test("A maximum below 1 is treated as 1")
    func smallMaximum() {
        #expect(BadgeCount(count: 1, maximum: 0) == .exact(1))
        #expect(BadgeCount(count: 2, maximum: -5) == .overflow(maximum: 1))
    }

    @Test("VoiceOver reads a symbol badge's name, and skips one without a name, whose row says what it means")
    @MainActor
    func symbolReading() {
        let named = Badge(Text(verbatim: "Mentioned"), systemImage: "at").accessibility
        #expect(named == .reading(.given(Text(verbatim: "Mentioned"))))
        #expect(Badge(systemImage: "at").accessibility == .hidden)
    }
}

struct BadgeMetricsTests {
    /// A density, and the side a badge is at least there at the default text size: with the kit's own least side,
    /// and with tokens that set 24 points.
    struct SideCase: Sendable, CustomTestStringConvertible {
        var density: Theme.Density
        var standard: CGFloat
        var tokens24: CGFloat

        var testDescription: String { "\(density)" }
    }

    static let sides = [
        SideCase(density: .compact, standard: 14, tokens24: 18),
        SideCase(density: .regular, standard: 18, tokens24: 24),
        SideCase(density: .comfortable, standard: 22, tokens24: 30)
    ]

    /// The side a badge with `tokens` is at least at `density`, while caption text is drawn at `textScale` times its
    /// default size.
    static func side(_ tokens: BadgeTokens, _ density: Theme.Density = .regular, textScale: CGFloat = 1) -> CGFloat {
        BadgeMetrics.minimumSide(tokens, density: density, textScale: textScale)
    }

    @Test("A badge is at least as tall as a line of caption text, so a one-digit count sits in a circle")
    func minimumSide() {
        #expect(Self.side(BadgeTokens()) >= Typography.pointSize(of: .caption))
    }

    @Test("A badge's least side is 18 points, or its tokens', scaled by the density onto the 2-point grid",
          arguments: sides)
    func scaledSide(_ sides: SideCase) {
        #expect(Self.side(BadgeTokens(), sides.density) == sides.standard)
        #expect(Self.side(BadgeTokens(minimumSide: 24), sides.density) == sides.tokens24)
    }

    @Test("A badge's least side grows with the caption's text, up to twice, and never shrinks with it")
    func grownSide() {
        #expect(Self.side(BadgeTokens(), textScale: 1.5) == 27)
        #expect(Self.side(BadgeTokens(), textScale: 4) == 36)
        #expect(Self.side(BadgeTokens(), textScale: 0.8) == 18)
        #expect(Self.side(BadgeTokens(minimumSide: 24), textScale: 1.5) == 36)
        #expect(Self.side(BadgeTokens(minimumSide: 24), textScale: 4) == 48)
        #expect(Self.side(BadgeTokens(minimumSide: 24), textScale: 0.8) == 24)
        #expect(Self.side(BadgeTokens(minimumSide: 24), .compact, textScale: 1.5) == 27)
    }

    /// Telugu's marks under a wrapped badge's words drew past its fill at the largest text size, where the space
    /// under them stayed at the smallest spacing.
    @Test("A badge's words on one line have no space above and below; wrapped, the room for their marks, as it grows")
    func verticalPadding() {
        let spacing = Spacing.standard
        for textScale in [1, 1.5, 3.33] as [CGFloat] {
            let room = TextMarkRoom.room(spacing: spacing, textScale: textScale)
            #expect(BadgeMetrics.verticalPadding(stacksContent: false, spacing: spacing, typeScale: textScale) == 0)
            #expect(BadgeMetrics.verticalPadding(stacksContent: true, spacing: spacing, typeScale: textScale) == room)
        }
        #expect(BadgeMetrics.verticalPadding(stacksContent: true, spacing: spacing, typeScale: 3.33) == 8)
    }

    @Test("A least side below 2 points, or one that isn't a number, is 2 points at every density",
          arguments: [-4, 0, 1, CGFloat.nan])
    func sideFloor(token: CGFloat) {
        for density in Theme.Density.allCases {
            #expect(Self.side(BadgeTokens(minimumSide: token), density) == 2, "\(density)")
        }
    }

    @Test("A one-digit count badge is drawn as tall as its least side at every density, the kit's or its tokens'",
          arguments: sides)
    @MainActor
    func drawnSide(_ sides: SideCase) throws {
        func height(_ tokens: BadgeTokens) throws -> Int {
            var theme = Theme.solid
            theme.density = sides.density
            // At the smallest text size a line of caption text is shorter than the least side at every density, and
            // the side never shrinks with the text, so the badge is exactly as tall as its least side.
            let badge = Badge(count: 7)
                .componentTokens(\.badge, tokens)
                .theme(theme)
                .dynamicTypeSize(.xSmall)
            return try #require(OffscreenDrawing.image(of: badge, scale: 1)).height
        }
        #expect(try height(BadgeTokens()) == Int(sides.standard))
        #expect(try height(BadgeTokens(minimumSide: 24)) == Int(sides.tokens24))
    }
}

@MainActor
struct BadgeAccessibilityTests {
    @Test("VoiceOver reads a count or words as they show, a count over the maximum as More than, a discount in words")
    func reading() {
        #expect(Badge(count: 7).accessibility == ViewAccessibility())
        #expect(Badge(Text(verbatim: "New")).accessibility == ViewAccessibility())
        #expect(Badge(count: 1_000).accessibility.englishLabel == "More than 99")
        #expect(Badge(count: 12, maximum: 9).accessibility.englishLabel == "More than 9")
        #expect(Badge(discount: Decimal(string: "0.5")).accessibility.englishLabel == "50 percent off")
    }

    @Test("A badge that shows nothing has nothing for VoiceOver to read")
    func empty() {
        #expect(Badge(count: 0).accessibility.isHidden)
        #expect(Badge(discount: nil).accessibility.isHidden)
        #expect(Badge(discount: Decimal(string: "0.004")).accessibility.isHidden)
    }

    @Test("A badge is never a control: it takes no taps of its own")
    func notAControl() {
        #expect(!Badge(count: 7).accessibility.isControl)
    }
}
