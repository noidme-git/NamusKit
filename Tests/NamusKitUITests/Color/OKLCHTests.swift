import Foundation
import Testing
@testable import NamusKitUI

struct OKLCHTests {
    @Test("White and black sit at the ends of lightness, without chroma")
    func extremes() {
        let white = OKLCH(.white)
        let black = OKLCH(.black)
        #expect(abs(white.lightness - 1) < 0.001)
        #expect(white.chroma < 0.001)
        #expect(abs(black.lightness) < 0.001)
        #expect(black.chroma < 0.001)
    }

    @Test("Greys have no chroma, and vivid colours have plenty")
    func chroma() {
        #expect(OKLCH(SRGBColor(hex: 0xFF0000)).chroma > 0.2)
        for value in [0, 1, 0x66, 0x80, 0xFE, 0xFF] as [UInt8] {
            #expect(OKLCH(SRGBColor(red: value, green: value, blue: value)).chroma == 0)
        }
    }

    @Test("Searching a grey's lightness finds a grey", arguments: [0x808080, 0xFFFFFF, 0xDDDDDD] as [SRGBColor])
    func greysStayGrey(grey: SRGBColor) {
        for ratio in stride(from: 3.0, through: 12, by: 0.25) {
            let found = OKLCH(grey).adjusted(darker: true, toReach: ratio, against: [.white])
            #expect(found.red == found.green && found.green == found.blue, "\(found) for \(ratio):1")
        }
    }

    @Test("Converting to OKLCH and back gives the same colour", arguments: AccentSweep.seeds)
    func roundTrip(color: SRGBColor) {
        let back = OKLCH(color).srgb
        #expect(abs(Int(back.red) - Int(color.red)) <= 1)
        #expect(abs(Int(back.green) - Int(color.green)) <= 1)
        #expect(abs(Int(back.blue) - Int(color.blue)) <= 1)
    }

    @Test("A colour outside sRGB loses chroma, not hue, to fit")
    func gamutMapping() {
        let vivid = OKLCH(lightness: 0.7, chroma: 0.4, hue: 2.0)
        let mapped = OKLCH(vivid.srgb)
        #expect(mapped.chroma < vivid.chroma)
        #expect(AccentSweep.hueDistance(mapped.hue, vivid.hue) < 0.1)
        #expect(abs(mapped.lightness - vivid.lightness) < 0.02)
    }

    @Test("Lightness and chroma are kept in range")
    func clamps() {
        let color = OKLCH(lightness: 0.5, chroma: 0.1, hue: 1)
        #expect(color.with(lightness: 1.4).lightness == 1)
        #expect(color.with(lightness: -0.2).lightness == 0)
        #expect(color.with(chroma: -1).chroma == 0)
        #expect(color.with(lightness: 0.3).hue == color.hue)
    }

    @Test("The lightness search keeps a colour that already reads, exactly as given", arguments: AccentSweep.seeds)
    func searchKeepsReadable(color: SRGBColor) {
        let backgrounds: [SRGBColor] = [.white, 0xF2F2F7]
        let ratio = backgrounds.map(color.contrastRatio(with:)).min() ?? 1
        #expect(color.adjusted(darker: true, toReach: ratio, against: backgrounds) == color)
        // Every colour reaches 1:1, so the OKLCH search returns where it started.
        #expect(OKLCH(color).adjusted(darker: true, toReach: 1, against: backgrounds) == OKLCH(color).srgb)
    }

    @Test("The lightness search stops at the first lightness that reads", arguments: [4.5, 7, 3] as [Double])
    func searchFindsTheBoundary(ratio: Double) {
        let yellow = OKLCH(SRGBColor(hex: 0xFFD60A))
        let found = yellow.adjusted(darker: true, toReach: ratio, against: [.white])
        #expect(found.contrastRatio(with: .white) >= ratio)
        // A little lighter no longer reads: the search went no further than it needed.
        let lighter = yellow.with(lightness: OKLCH(found).lightness + 0.02).srgb
        #expect(lighter.contrastRatio(with: .white) < ratio)
    }

    @Test("An impossible ratio ends at black or white instead of searching forever")
    func impossibleRatio() {
        let darkened = OKLCH(SRGBColor(hex: 0x808080)).adjusted(darker: true, toReach: 30, against: [.white])
        #expect(darkened == .black)
        let lightened = OKLCH(SRGBColor(hex: 0x808080)).adjusted(darker: false, toReach: 30, against: [.black])
        #expect(lightened == .white)
    }

    @Test("A hue wash is as strong as its seed is colourful")
    func washStrength() {
        #expect(HueWash(OKLCH(SRGBColor(hex: 0x808080))).strength < 0.01)
        #expect(HueWash(OKLCH(SRGBColor(hex: 0x5B4BEB))).strength == 1)
        #expect(HueWash.neutral.color(lightness: 0.5, chroma: 0.2).chroma == 0)
    }
}
