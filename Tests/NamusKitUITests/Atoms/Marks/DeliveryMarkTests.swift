import SwiftUI
import Testing
@testable import NamusKitUI

/// The delivery mark: its glyph and colour for each status, what VoiceOver reads, and that it reads on both bubbles.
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

    /// Read differed from delivered only by colour: with Differentiate Without Color on, or over media where every
    /// mark is one colour, the two were the same mark.
    @Test("Read never differs from delivered by colour alone", arguments: [false, true], [false, true])
    func readByShape(onMedia: Bool, differentiatesWithoutColor: Bool) {
        let read = DeliveryMarkLook(.read, onMedia: onMedia, differentiatesWithoutColor: differentiatesWithoutColor)
        let delivered = DeliveryMarkLook(
            .delivered,
            onMedia: onMedia,
            differentiatesWithoutColor: differentiatesWithoutColor
        )
        if onMedia || differentiatesWithoutColor {
            #expect(read.weight == DeliveryMarkMetrics.heavyWeight && delivered.weight == DeliveryMarkMetrics.weight)
        } else {
            #expect(read.weight == delivered.weight)
            #expect(read.coloring != delivered.coloring)
        }
    }

    @Test("VoiceOver reads the status in words, and a long press shows the small mark large", arguments: [
        (DeliveryStatus.pending, "Sending"), (.sent, "Sent"), (.delivered, "Delivered"), (.read, "Read"),
        (.failed, "Not sent")
    ] as [(DeliveryStatus, String)])
    func reading(status: DeliveryStatus, words: String) {
        let reading = DeliveryMark.reading(for: status)
        #expect(reading.englishLabel == words)
        #expect(reading.value == nil && reading.traits == [] && !reading.isHidden)
        #expect(reading.showsLargeContentViewer)
    }

    @Test("The mark is the theme's smallest caption at the default text size, at every text size")
    func fixedSize() {
        #expect(DeliveryMarkMetrics.textStyle == .caption2)
        #expect(DeliveryMarkMetrics.textSize == .large)
    }

    @Test("Every mark reads on both bubbles, in every family and appearance, for a sweep of brands",
          arguments: ThemeFamily.allCases)
    func contrast(family: ThemeFamily) throws {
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
