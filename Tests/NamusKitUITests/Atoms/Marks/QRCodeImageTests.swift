import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// A QR code: drawn with its quiet zone, refused when too long, dark on light in every theme, and what VoiceOver
/// reads.
struct QRCodeImageTests {
    @Test("A string is too long past the 2,331 bytes a code holds, counted in UTF-8, as Core Image draws them")
    func capacity() {
        guard case .modules = QRCodeRendering.draw(String(repeating: "a", count: 2_331)) else {
            Issue.record("the longest string a code holds wasn't drawn")
            return
        }
        #expect(!QRCodeRendering.isTooLong(String(repeating: "a", count: 2_331)))
        #expect(QRCodeRendering.isTooLong(String(repeating: "a", count: 2_332)))
        // Each of these letters is three bytes.
        #expect(QRCodeRendering.isTooLong(String(repeating: "अ", count: 778)))
        #expect(!QRCodeRendering.isTooLong(String(repeating: "अ", count: 777)))
    }

    @Test("A code is square, at one pixel a module, inside a clear quiet zone of at least four modules")
    func modules() throws {
        guard case .modules(let image) = QRCodeRendering.draw("https://example.com/invite/abc123") else {
            Issue.record("the code wasn't drawn")
            return
        }
        #expect(image.width == image.height)
        #expect(image.width >= 21 + 2 * Int(QRCodeRendering.quietZoneModules))
        let pixels = try #require(Pixels(image))
        let zone = Int(QRCodeRendering.quietZoneModules)
        let inner = PixelFrame(left: zone, top: zone, width: image.width - 2 * zone, height: image.height - 2 * zone)
        #expect(pixels.isVisible(inside: inner))
        #expect(!pixels.isVisible(outside: inner))
        // The finder pattern's corner module, the first dark one down the diagonal, is past the quiet zone.
        let corner = (0..<image.width).first { pixels.colour(column: $0, row: $0).alpha == 255 }
        #expect((corner ?? 0) >= zone)
    }

    @Test("A string too long for a code isn't drawn")
    func tooLong() {
        guard case .tooLong = QRCodeRendering.draw(String(repeating: "x", count: 3_000)) else {
            Issue.record("a string too long was drawn")
            return
        }
    }

    @Test("The code is the light appearance's text on its surface in every family, at the contrast the theme reads",
          arguments: ThemeFamily.allCases)
    func darkOnLight(family: ThemeFamily) {
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let appearance = QRCodeColors.appearance(contrast: contrast)
            #expect(appearance.colorScheme == .light && appearance.contrast == contrast)
            let palette = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true)).palette(for: appearance)
            #expect(palette.primaryText.relativeLuminance < palette.surface.relativeLuminance)
            let needed: ContrastRequirement = contrast == .increased || family == .highContrast ? .enhancedText : .text
            #expect(needed.isMet(by: palette.primaryText.contrastRatio(with: palette.surface)))
        }
    }

    @Test("VoiceOver reads the app's label as an image, never the code, and says when it couldn't be drawn")
    @MainActor
    func reading() {
        let label = Text(verbatim: "Your code")
        let drawn = QRCodeImage.reading(label: label, outcome: nil)
        #expect(drawn == AccessibilityReading(label: .given(label), traits: .isImage))
        #expect(QRCodeImage.reading(label: label, outcome: .tooLong).value != nil)
        #expect(QRCodeImage.reading(label: label, outcome: .failed).value != nil)
    }
}
