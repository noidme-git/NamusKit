import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The delivery mark: its glyph and colour for each status, the read mark's own shape, what VoiceOver reads, that it
/// keeps its size, and that it reads on both bubbles.
@MainActor
struct DeliveryMarkTests {
    @Test("Each status has its glyph: a clock, one check, two checks, two checks, a warning")
    func glyphs() {
        let glyphs = DeliveryStatus.allCases.map {
            DeliveryMarkLook($0, onMedia: false, differentiatesWithoutColor: false).glyph
        }
        #expect(glyphs == [
            .symbol("clock"), .symbol("checkmark"), .doubled("checkmark"), .doubled("checkmark"),
            .symbol("exclamationmark.circle.fill")
        ])
    }

    @Test("On a bubble the marks take the colour for marks, read the accent, failed danger; over media, the surface's")
    func colouring() {
        let onBubble = DeliveryStatus.allCases.map {
            DeliveryMarkLook($0, onMedia: false, differentiatesWithoutColor: false).coloring
        }
        #expect(onBubble == [.neutral, .neutral, .neutral, .accent, .danger])
        for status in DeliveryStatus.allCases {
            #expect(DeliveryMarkLook(status, onMedia: true, differentiatesWithoutColor: false).coloring == .inherited)
        }
    }

    /// Read differed from delivered only by colour, so with Differentiate Without Color on the two were the same
    /// mark; then a heavier weight, a sub-point stroke at the mark's size. Only that setting changes the read mark's
    /// shape (Decision D6): the mark looks as it did otherwise, over media too.
    @Test("With Differentiate Without Color, read is checks in filled circles; otherwise it differs only in colour",
          arguments: [false, true], [false, true])
    func readByShape(onMedia: Bool, differentiatesWithoutColor: Bool) {
        let read = DeliveryMarkLook(.read, onMedia: onMedia, differentiatesWithoutColor: differentiatesWithoutColor)
        let delivered = DeliveryMarkLook(
            .delivered,
            onMedia: onMedia,
            differentiatesWithoutColor: differentiatesWithoutColor
        )
        #expect(delivered.glyph == .doubled("checkmark"))
        if differentiatesWithoutColor {
            #expect(read.glyph == .doubled("checkmark.circle.fill"))
            #expect(read.glyph.systemImage != delivered.glyph.systemImage)
        } else {
            #expect(read.glyph == delivered.glyph)
            #expect(read.coloring != delivered.coloring || onMedia)
        }
    }

    /// The shape was only compared as a value: nothing showed it survives the icon and changes the drawing.
    @Test("Drawn with Differentiate Without Color, read has far more ink than delivered; drawn without it, the same",
          arguments: [false, true])
    @MainActor
    func readDrawsItsOwnShape(onMedia: Bool) throws {
        func ink(_ status: DeliveryStatus, differentiatesWithoutColor: Bool) throws -> Int {
            let mark = DeliveryMark(status, onMedia: onMedia)
                .foregroundStyle(.black)
                .theme(.solid)
                .environment(\._accessibilityDifferentiateWithoutColor, differentiatesWithoutColor)
            let image = try #require(OffscreenDrawing.image(of: mark))
            return try #require(Pixels(image)).ink
        }
        let read = try ink(.read, differentiatesWithoutColor: true)
        let delivered = try ink(.delivered, differentiatesWithoutColor: true)
        #expect(Double(read) > Double(delivered) * 1.5, "read \(read), delivered \(delivered)")
        #expect(try ink(.read, differentiatesWithoutColor: false) == ink(.delivered, differentiatesWithoutColor: false))
    }

    @Test("VoiceOver reads the status in words, and a long press shows the small mark large", arguments: [
        (DeliveryStatus.pending, "Sending"), (.sent, "Sent"), (.delivered, "Delivered"), (.read, "Read"),
        (.failed, "Not sent")
    ] as [(DeliveryStatus, String)])
    func reading(status: DeliveryStatus, words: String) {
        let accessibility = DeliveryMark.accessibility(for: status)
        #expect(accessibility.englishLabel == words)
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.value == nil && accessibility.traits == [] && !accessibility.isHidden)
        #expect(accessibility.showsLargeContentViewer)
    }

    @Test("The mark is the theme's smallest caption at the default text size, at every text size")
    func fixedSize() {
        #expect(DeliveryMarkMetrics.textStyle == .caption2)
        #expect(DeliveryMarkMetrics.textSize == .large)
    }

    /// Only the constants were checked: the mark drawn at the largest text size must be the size it is by default.
    @Test(
        "Drawn at the largest text size, the mark is the size it is at the default one",
        .enabled("Only where text grows with the text size, as on iOS") {
            await OffscreenDrawing.textGrowsWithTextSize
        },
        arguments: [DeliveryStatus.pending, .read, .failed]
    )
    @MainActor
    func keepsItsSizeWhenDrawn(status: DeliveryStatus) throws {
        func drawn(_ textSize: DynamicTypeSize) throws -> Pixels {
            let mark = DeliveryMark(status).theme(.solid).environment(\.dynamicTypeSize, textSize)
            let image = try #require(OffscreenDrawing.image(of: mark))
            return try #require(Pixels(image))
        }
        let standard = try drawn(.large)
        let largest = try drawn(.accessibility5)
        #expect(largest.width == standard.width && largest.height == standard.height)
        #expect(largest.ink == standard.ink)
    }

    @Test("Every mark reads on both bubbles, in every family and appearance, for a sweep of brands",
          arguments: Theme.Family.allCases)
    func contrast(family: Theme.Family) throws {
        for accent in AccentSweep.seeds.prefix(12) {
            let theme = family.theme(brand: Brand(accent: accent, tintsSurfaces: true))
            for appearance in Appearance.allCases {
                let palette = theme.palette(for: appearance)
                let increased = appearance.isIncreasedContrast || family == .highContrast
                let needed: ContrastRequirement = increased ? .enhancedLargeText : .nonText
                for status in DeliveryStatus.allCases {
                    let look = DeliveryMarkLook(status, onMedia: false, differentiatesWithoutColor: false)
                    let colour = try #require(look.coloring.color(in: palette))
                    for role in BubbleSurfaceTests.bubbles {
                        for background in BubbleSurfaceTests.backgrounds(role, theme: theme, appearance: appearance) {
                            let ratio = colour.contrastRatio(with: background)
                            #expect(needed.isMet(by: ratio), "\(family) \(accent) \(status) on \(role), \(appearance)")
                        }
                    }
                }
            }
        }
    }
}
