import SwiftUI
import Testing
@testable import NamusKitUI

struct SRGBColorTests {
    @Test("A hex number splits into its components and back")
    func hexRoundTrip() {
        let color = SRGBColor(hex: 0x007AFF)
        #expect(color.red == 0x00)
        #expect(color.green == 0x7A)
        #expect(color.blue == 0xFF)
        #expect(color.hex == 0x007AFF)
        #expect(SRGBColor(red: 0x12, green: 0x34, blue: 0x56).hex == 0x123456)
    }

    @Test("An integer literal is a hex colour")
    func integerLiteral() {
        let color: SRGBColor = 0xFF9500
        #expect(color == SRGBColor(red: 0xFF, green: 0x95, blue: 0x00))
    }

    @Test("Its description is #RRGGBB, padded and in upper case", arguments: [
        (0x007AFF, "#007AFF"), (0x00000A, "#00000A"), (0xFFFFFF, "#FFFFFF"), (0x000000, "#000000"),
        (0xABCDEF, "#ABCDEF")
    ] as [(SRGBColor, String)])
    func description(color: SRGBColor, text: String) {
        #expect(color.description == text)
    }

    @Test("Six hex digits parse, with or without a leading #, in either case", arguments: [
        ("#007AFF", 0x007AFF), ("007aff", 0x007AFF), ("#FfFfFf", 0xFFFFFF), ("000000", 0x000000)
    ] as [(String, UInt32)])
    func parsesHexText(text: String, hex: UInt32) {
        #expect(SRGBColor(hexString: text)?.hex == hex)
    }

    /// Integer parsing would accept a sign, and Unicode calls fullwidth digits hex digits; neither is a colour.
    @Test("Anything else doesn't parse", arguments: [
        "", "#", "#12345", "#1234567", "12345", "GGGGGG", "0x07AF", " 007AFF", "007AFF ", "##07AFF",
        "+07AFF", "#-07AFF",
        "\u{FF10}07AFF", "\u{0660}\u{0660}7AFF"
    ])
    func refusesOtherText(text: String) {
        #expect(SRGBColor(hexString: text) == nil)
    }

    @Test("A number from run time is a colour only if it fits 0xRRGGBB", arguments: [
        (0x007AFF, SRGBColor(hex: 0x007AFF)), (0xFFFFFF, .white), (0x000000, .black),
        (0xFF00_7AFF, nil), (0x0100_0000, nil), (UInt32.max, nil)
    ] as [(UInt32, SRGBColor?)])
    func validatesHexNumbers(hex: UInt32, color: SRGBColor?) {
        #expect(SRGBColor(validatingHex: hex) == color)
    }

    #if os(macOS)
    /// Only the Mac runs exit tests.
    @Test("A literal with an alpha byte is a programming error")
    func refusesAlphaInALiteral() async {
        await #expect(processExitsWith: .failure) { _ = SRGBColor(hex: 0xFF00_7AFF) }
    }
    #endif

    @Test("White's luminance is 1 and black's 0")
    func luminanceExtremes() {
        #expect(abs(SRGBColor.white.relativeLuminance - 1) < 1e-12)
        #expect(SRGBColor.black.relativeLuminance == 0)
    }

    @Test("Black on white is 21:1, whichever is the text")
    func blackOnWhite() {
        #expect(abs(SRGBColor.black.contrastRatio(with: .white) - 21) < 1e-9)
        #expect(SRGBColor.white.contrastRatio(with: .black) == SRGBColor.black.contrastRatio(with: .white))
    }

    @Test("A colour against itself is 1:1", arguments: [0x000000, 0x007AFF, 0xFFFFFF] as [SRGBColor])
    func noContrastWithItself(color: SRGBColor) {
        #expect(color.contrastRatio(with: color) == 1)
    }

    /// Known values: #767676 is the lightest grey that reads on white at AA (4.54:1); #777777 is 4.48:1. #007AFF on
    /// white is 4.02:1.
    @Test("Contrast matches WCAG's known values", arguments: [
        (0x767676, 4.5422), (0x777777, 4.4781), (0x007AFF, 4.0170), (0x808080, 3.9494)
    ] as [(SRGBColor, Double)])
    func knownContrast(color: SRGBColor, ratio: Double) {
        #expect(abs(color.contrastRatio(with: .white) - ratio) < 0.0005)
    }

    @Test("The lightest grey that reads on white meets the text requirement; one step lighter doesn't")
    func textBoundary() {
        #expect(ContrastRequirement.text.isMet(by: SRGBColor(hex: 0x767676).contrastRatio(with: .white)))
        #expect(ContrastRequirement.text.isMet(by: SRGBColor(hex: 0x777777).contrastRatio(with: .white)) == false)
    }

    @Test("Black at half opacity over white is mid grey")
    func compositesHalfway() {
        #expect(SRGBColor.black.composited(over: .white, opacity: 0.5) == SRGBColor(hex: 0x808080))
    }

    @Test("Compositing mixes each channel and rounds")
    func compositesByChannel() {
        // Red 0 × 0.12 + 255 × 0.88 = 224.4, green 122 × 0.12 + 255 × 0.88 = 239.04, blue stays 255.
        #expect(SRGBColor(hex: 0x007AFF).composited(over: .white, opacity: 0.12) == SRGBColor(hex: 0xE0EFFF))
    }

    @Test("Opacity outside 0 to 1 is clamped")
    func clampsOpacity() {
        let accent = SRGBColor(hex: 0x007AFF)
        #expect(accent.composited(over: .white, opacity: 1.5) == accent)
        #expect(accent.composited(over: .white, opacity: -1) == .white)
    }

    @Test("A colour that already reads comes back unchanged")
    func keepsAReadableColour() {
        #expect(SRGBColor.black.ensuringContrast(.text, against: [.white]) == .black)
        #expect(SRGBColor(hex: 0x767676).ensuringContrast(.text, against: [.white]) == SRGBColor(hex: 0x767676))
    }

    @Test("A light colour is darkened on light backgrounds until it reads, keeping its hue", arguments: [
        0xFFD60A, 0x34C759, 0x5AC8FA, 0xFF9500
    ] as [SRGBColor])
    func darkensOnLight(seed: SRGBColor) {
        let backgrounds: [SRGBColor] = [.white, 0xF2F2F7, 0xE5E5EA]
        let readable = seed.ensuringContrast(.text, against: backgrounds)
        for background in backgrounds {
            #expect(readable.contrastRatio(with: background) >= 4.5, "\(readable) on \(background)")
        }
        #expect(readable.relativeLuminance < seed.relativeLuminance)
        #expect(AccentSweep.hueDistance(OKLCH(readable).hue, OKLCH(seed).hue) < 0.2)
    }

    @Test("A dark colour is lightened on dark backgrounds until it reads")
    func lightensOnDark() {
        let seed = SRGBColor(hex: 0x0040DD)
        let backgrounds: [SRGBColor] = [.black, 0x1C1C1E]
        let readable = seed.ensuringContrast(.text, against: backgrounds)
        for background in backgrounds {
            #expect(readable.contrastRatio(with: background) >= 4.5)
        }
        #expect(readable.relativeLuminance > seed.relativeLuminance)
    }

    @Test("It meets the larger requirements too")
    func meetsEnhancedText() {
        let readable = SRGBColor(hex: 0x007AFF).ensuringContrast(.enhancedText, against: [.white])
        #expect(readable.contrastRatio(with: .white) >= 7)
    }

    /// Black and white sit on both sides of every colour: only a narrow band between them reads on both at 4.5:1.
    @Test("Against backgrounds lighter and darker than it, a colour moves between them", arguments: [
        0xFFD60A, 0x34C759, 0x007AFF, 0x808080, 0x000000, 0xFFFFFF
    ] as [SRGBColor])
    func readsBetweenBlackAndWhite(seed: SRGBColor) {
        let backgrounds: [SRGBColor] = [.black, .white]
        let readable = seed.ensuringContrast(.text, against: backgrounds)
        for background in backgrounds {
            #expect(readable.contrastRatio(with: background) >= 4.5, "\(readable) on \(background)")
        }
    }

    @Test("Icons find the gap between a light and a dark surface, in their own hue", arguments: [
        0xFFD60A, 0x34C759
    ] as [SRGBColor])
    func iconsReadOnLightAndDark(seed: SRGBColor) {
        let backgrounds: [SRGBColor] = [.white, 0x1C1C1E]
        let readable = seed.ensuringContrast(.nonText, against: backgrounds)
        for background in backgrounds {
            #expect(readable.contrastRatio(with: background) >= 3, "\(readable) on \(background)")
        }
        #expect(AccentSweep.hueDistance(OKLCH(readable).hue, OKLCH(seed).hue) < 0.05)
    }

    @Test("Between backgrounds, it stops at the edge nearest where it started")
    func stopsAtTheNearestEdge() {
        let readable = SRGBColor(hex: 0xFFD60A).ensuringContrast(.text, against: [.black, .white])
        // The yellow started lighter: a little lighter than the result no longer reads on white.
        let nearer = OKLCH(readable).with(lightness: OKLCH(readable).lightness + 0.02).srgb
        #expect(nearer.contrastRatio(with: .white) < 4.5)
    }

    /// Against mid-grey, a colour reads either well below it or well above it. The yellow is a step from the light
    /// side; the violet is nearer the dark one.
    @Test("With room on both sides, it moves the shorter way", arguments: [
        (0xFFD60A, true), (0x6B4FD8, false)
    ] as [(SRGBColor, Bool)])
    func movesTheShorterWay(seed: SRGBColor, lightens: Bool) {
        let grey: SRGBColor = 0x808080
        let readable = seed.ensuringContrast(.nonText, against: [grey])
        #expect(readable.contrastRatio(with: grey) >= 3)
        #expect((readable.relativeLuminance > seed.relativeLuminance) == lightens)
    }

    /// Nothing reads at 7:1 on both black and white (the best is √21, about 4.58:1), and nothing at 4.5:1 on both
    /// white and a dark grey (the best is about 4.12:1).
    @Test("When nothing meets the requirement, the result does about as well as any colour can", arguments: [
        0xFFD60A, 0x34C759, 0x007AFF, 0x808080
    ] as [SRGBColor])
    func bestWhenNothingReads(seed: SRGBColor) {
        let onBlackAndWhite = seed.ensuringContrast(.enhancedText, against: [.black, .white])
        #expect(onBlackAndWhite.lowestContrast(against: [.black, .white]) > 4.5)
        let onWhiteAndGrey = seed.ensuringContrast(.text, against: [.white, 0x1C1C1E])
        #expect(onWhiteAndGrey.lowestContrast(against: [.white, 0x1C1C1E]) > 4.1)
    }

    @Test("With no backgrounds there's nothing to meet")
    func noBackgrounds() {
        #expect(SRGBColor(hex: 0xFFD60A).ensuringContrast(.text, against: []) == SRGBColor(hex: 0xFFD60A))
    }

    @Test("A SwiftUI colour made from it draws the same components")
    func swiftUIColour() {
        let resolved = Color(SRGBColor(hex: 0x336699)).resolve(in: EnvironmentValues())
        #expect(abs(resolved.red - Float(0x33) / 255) < 0.001)
        #expect(abs(resolved.green - Float(0x66) / 255) < 0.001)
        #expect(abs(resolved.blue - Float(0x99) / 255) < 0.001)
        #expect(resolved.opacity == 1)
    }
}
